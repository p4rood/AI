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
            files: [CatalogFile(label: "جامع البيان", url: "https://raw.githubusercontent.com/OpenITI/0325AH/515c48147f3da852f6c2a0a8edc3f703a206a335/data/0310Tabari/0310Tabari.JamicBayan/0310Tabari.JamicBayan.Shamela0007798-ara1.inProgress", expectedBytes: 28941935)],
            blockedReason: nil),
        CatalogBook(
            id: "fath-al-bari", title: "فتح الباري وهدي الساري",
            author: "ابن حجر — دار المعرفة/الخطيب بحسب الترويسة، بلا عناوين أبواب، غير مدقق",
            aliases: ["فتح الباري", "هدي الساري", "شرح البخاري", "ابن حجر"],
            files: [
                CatalogFile(label: "هدي الساري", url: "https://raw.githubusercontent.com/OpenITI/0875AH/84bcccb29e25e83b29d8a662c20a088d0d278a43/data/0852IbnHajarCasqalani/0852IbnHajarCasqalani.MuqaddimatFathBari/0852IbnHajarCasqalani.MuqaddimatFathBari.JK000136-ara1", expectedBytes: 2359973),
                CatalogFile(label: "فتح الباري", url: "https://raw.githubusercontent.com/OpenITI/0875AH/84bcccb29e25e83b29d8a662c20a088d0d278a43/data/0852IbnHajarCasqalani/0852IbnHajarCasqalani.FathBari/0852IbnHajarCasqalani.FathBari.JK000166-ara1", expectedBytes: 30536105),
            ],
            blockedReason: nil),
        CatalogBook(
            id: "bukhari", title: "صحيح البخاري",
            author: "البخاري — البغا/دار ابن كثير 1407هـ بحسب الترويسة، لا السلطانية، غير مدقق",
            aliases: ["البخاري", "صحيح البخاري"],
            files: [CatalogFile(label: "صحيح البخاري", url: "https://raw.githubusercontent.com/OpenITI/0275AH/bcd338b0a4d98cfda90ff189320ddc4142e0f992/data/0256Bukhari/0256Bukhari.Sahih/0256Bukhari.Sahih.JK000110-ara1.completed", expectedBytes: 5524762)],
            blockedReason: nil),
        CatalogBook(
            id: "muslim", title: "صحيح مسلم",
            author: "مسلم — دار إحياء التراث بحسب الترويسة، صفحاته مضطربة، غير مدقق",
            aliases: ["مسلم", "صحيح مسلم"],
            files: [CatalogFile(label: "صحيح مسلم", url: "https://raw.githubusercontent.com/OpenITI/0275AH/bcd338b0a4d98cfda90ff189320ddc4142e0f992/data/0261Muslim/0261Muslim.Sahih/0261Muslim.Sahih.Shamela0001727-ara1.mARkdown", expectedBytes: 4933663)],
            blockedReason: nil),
        CatalogBook(
            id: "tawhid", title: "كتاب التوحيد",
            author: "محمد بن عبد الوهاب — مطابع الرياض بحسب الترويسة، غير مدقق",
            aliases: ["كتاب التوحيد", "التوحيد"],
            files: [CatalogFile(label: "كتاب التوحيد", url: "https://raw.githubusercontent.com/OpenITI/1225AH/4ec30fc763750fc1233d3774c4416b28c5c8b886/data/1206IbnCabdWahhab/1206IbnCabdWahhab.Tawhid/1206IbnCabdWahhab.Tawhid.JK006870-ara1", expectedBytes: 167394)],
            blockedReason: nil),
        CatalogBook(
            id: "wasitiyah", title: "العقيدة الواسطية",
            author: "ابن تيمية — ابن مانع 1412هـ، وفي آخر الملف سطر شارد، غير مدقق",
            aliases: ["الواسطية", "العقيدة الواسطية", "ابن تيمية"],
            files: [CatalogFile(label: "العقيدة الواسطية", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.CaqidaWasitiyya/0728IbnTaymiyya.CaqidaWasitiyya.JK000359-ara1", expectedBytes: 48960)],
            blockedReason: nil),
        // نواة ابن تيمية 24 عملاً من كتالوج مفحوص بالتزام مثبت
        // ba5be3fa48bd0787c636982937df1a3da102b5af (OpenITI CC BY-NC-SA 4.0)،
        // مجموعها الخام 73,486,828 بايت، نصوص مؤقتة غير مدققة،
        // تدخل المزامنة التلقائية. ليست كل مؤلفاته، والمؤجل بالاسم:
        // الفتاوى الكبرى وجامع الرسائل ومجموعة الرسائل ودقائق التفسير
        // وبقية الرسائل الصغيرة حتى كبت تكرار أوسع، وOCR غير المصحح
        // وابن عرفة والمكرر الجزئي مستبعدان. الواسطية قبلها في الترتيب
        // فمرجعها المفضل عند تكرار مقطعها داخل مجموع الفتاوى.
        CatalogBook(
            id: "ibn-taymiyyah-bayan-talbis-jahmiyya", title: "بيان تلبيس الجهمية في تأسيس بدعهم الكلامية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["بيان تلبيس الجهمية", "BayanTalbisJahmiyya"],
            files: [CatalogFile(label: "بيان تلبيس الجهمية", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.BayanTalbisJahmiyya/0728IbnTaymiyya.BayanTalbisJahmiyya.JK000382-ara1", expectedBytes: 2840074)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-bughyat-murtad", title: "بغية المرتاد في الرد على المتفلسفة والقرامطة والباطنية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["بغية المرتاد", "BughyatMurtad"],
            files: [CatalogFile(label: "بغية المرتاد", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.BughyatMurtad/0728IbnTaymiyya.BughyatMurtad.JK000374-ara1", expectedBytes: 518145)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-dar-tacarud", title: "درء تعارض العقل والنقل",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["درء تعارض العقل والنقل", "درء التعارض", "DarTacarud"],
            files: [CatalogFile(label: "درء تعارض العقل والنقل", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.DarTacarud/0728IbnTaymiyya.DarTacarud.JK000362-ara1", expectedBytes: 6523683)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-intisar", title: "الانتصار لأهل الأثر = نقض المنطق - ط عالم الفوائد",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الانتصار لأهل الأثر", "نقض المنطق", "Intisar"],
            files: [CatalogFile(label: "الانتصار لأهل الأثر", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.Intisar/0728IbnTaymiyya.Intisar.ShamAY0038316-ara1", expectedBytes: 511424)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-iqtida-sirat", title: "اقتضاء الصراط المستقيم مخالفة أصحاب الجحيم",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["اقتضاء الصراط المستقيم", "IqtidaSirat"],
            files: [CatalogFile(label: "اقتضاء الصراط المستقيم", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.IqtidaSirat/0728IbnTaymiyya.IqtidaSirat.JK000367-ara1", expectedBytes: 1108681)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-istighatha", title: "الإستغاثة في الرد على البكري",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الاستغاثة في الرد على البكري", "الاستغاثة", "Istighatha"],
            files: [CatalogFile(label: "الاستغاثة في الرد على البكري", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.Istighatha/0728IbnTaymiyya.Istighatha.JK000385-ara1", expectedBytes: 487885)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-istiqama", title: "الاستقامة",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الاستقامة", "Istiqama"],
            files: [CatalogFile(label: "الاستقامة", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.Istiqama/0728IbnTaymiyya.Istiqama.JK000028-ara1", expectedBytes: 1043705)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-jamic-masail", title: "جامع المسائل لابن تيمية ط عالم الفوائد - المجموعة الأولى",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["جامع المسائل", "JamicMasail"],
            files: [CatalogFile(label: "جامع المسائل", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.JamicMasail/0728IbnTaymiyya.JamicMasail.Sham19Y0016953Vols-ara1", expectedBytes: 5534592)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-jawab-sahih", title: "الجواب الصحيح لمن بدل دين المسيح",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الجواب الصحيح", "JawabSahih"],
            files: [CatalogFile(label: "الجواب الصحيح", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.JawabSahih/0728IbnTaymiyya.JawabSahih.JK000330-ara1", expectedBytes: 3254289)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-majmuc-fatawa", title: "مجموع الفتاوى — كتب ورسائل وفتاوى شيخ الإسلام ابن تيمية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["مجموع الفتاوى", "مجموع فتاوى ابن تيمية", "MajmucFatawa"],
            files: [CatalogFile(label: "مجموع الفتاوى", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.MajmucFatawa/0728IbnTaymiyya.MajmucFatawa.JK000381-ara1", expectedBytes: 28662193)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-minhaj-sunna", title: "منهاج السنة النبوية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["منهاج السنة", "MinhajSunna"],
            files: [CatalogFile(label: "منهاج السنة", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.MinhajSunna/0728IbnTaymiyya.MinhajSunna.JK000365-ara1", expectedBytes: 6157309)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-mustadrak-cala-majmuc-fatawa", title: "المستدرك على مجموع فتاوى شيخ الإسلام",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["المستدرك على مجموع الفتاوى", "MustadrakCalaMajmucFatawa"],
            files: [CatalogFile(label: "المستدرك على مجموع الفتاوى", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.MustadrakCalaMajmucFatawa/0728IbnTaymiyya.MustadrakCalaMajmucFatawa.Shamela0010284-ara1", expectedBytes: 2393463)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-nubuwwat", title: "النبوات",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["النبوات", "Nubuwwat"],
            files: [CatalogFile(label: "النبوات", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.Nubuwwat/0728IbnTaymiyya.Nubuwwat.JK000373-ara1", expectedBytes: 981323)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-qawacid-nuraniyya", title: "القواعد النورانية الفقهية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["القواعد النورانية", "QawacidNuraniyya"],
            files: [CatalogFile(label: "القواعد النورانية", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.QawacidNuraniyya/0728IbnTaymiyya.QawacidNuraniyya.Shamela0021729-ara1.completed", expectedBytes: 734654)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-radd-cala-akhnai", title: "الرد على الأخنائي واستحباب زيارة خير البرية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الرد على الأخنائي", "RaddCalaAkhnai"],
            files: [CatalogFile(label: "الرد على الأخنائي", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.RaddCalaAkhnai/0728IbnTaymiyya.RaddCalaAkhnai.JK000350-ara1", expectedBytes: 684627)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-radd-cala-mantiqiyyin", title: "الرد على المنطقيين",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الرد على المنطقيين", "RaddCalaMantiqiyyin"],
            files: [CatalogFile(label: "الرد على المنطقيين", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.RaddCalaMantiqiyyin/0728IbnTaymiyya.RaddCalaMantiqiyyin.JK000371-ara1", expectedBytes: 1255090)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-radd-cala-shadhili", title: "الرد على الشاذلي في حزبيه، وما صنفه في آداب الطريق",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الرد على الشاذلي", "RaddCalaShadhili"],
            files: [CatalogFile(label: "الرد على الشاذلي", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.RaddCalaShadhili/0728IbnTaymiyya.RaddCalaShadhili.Shamela0001463-ara1", expectedBytes: 334027)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-radd-cala-subki", title: "الرد على السبكي في مسألة تعليق الطلاق",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الرد على السبكي", "RaddCalaSubki"],
            files: [CatalogFile(label: "الرد على السبكي", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.RaddCalaSubki/0728IbnTaymiyya.RaddCalaSubki.Sham19Y0032384-ara1", expectedBytes: 1752528)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-safadiyya", title: "كتاب الصفدية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الصفدية", "Safadiyya"],
            files: [CatalogFile(label: "الصفدية", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.Safadiyya/0728IbnTaymiyya.Safadiyya.JK000368-ara1", expectedBytes: 1161220)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-sarim-maslul", title: "الصارم المسلول على شاتم الرسول",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الصارم المسلول", "SarimMaslul"],
            files: [CatalogFile(label: "الصارم المسلول", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.SarimMaslul/0728IbnTaymiyya.SarimMaslul.JK000370-ara1", expectedBytes: 1410814)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-sharh-caqida-isfahaniyya", title: "شرح العقيدة الأصفهانية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["شرح العقيدة الأصفهانية", "الأصفهانية", "SharhCaqidaIsfahaniyya"],
            files: [CatalogFile(label: "شرح العقيدة الأصفهانية", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.SharhCaqidaIsfahaniyya/0728IbnTaymiyya.SharhCaqidaIsfahaniyya.JK000375-ara1", expectedBytes: 552117)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-sharh-cumdat-fiqh", title: "شرح العمدة في الفقه",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["شرح العمدة", "SharhCumdatFiqh"],
            files: [CatalogFile(label: "شرح العمدة", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.SharhCumdatFiqh/0728IbnTaymiyya.SharhCumdatFiqh.JK000386-ara1", expectedBytes: 3259607)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-tanbih-rajul-caqil", title: "تنبيه الرجل العاقل على تمويه الجدل الباطل",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["تنبيه الرجل العاقل", "TanbihRajulCaqil"],
            files: [CatalogFile(label: "تنبيه الرجل العاقل", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.TanbihRajulCaqil/0728IbnTaymiyya.TanbihRajulCaqil.Sham19Y0018645-ara1", expectedBytes: 1106250)],
            blockedReason: nil),
        CatalogBook(
            id: "ibn-taymiyyah-tisciniyya", title: "التسعينية",
            author: "ابن تيمية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["التسعينية", "Tisciniyya"],
            files: [CatalogFile(label: "التسعينية", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.Tisciniyya/0728IbnTaymiyya.Tisciniyya.Sham19Y0017581-ara1", expectedBytes: 1219128)],
            blockedReason: nil),
        // نواة توسعة المكتبة 36 كتاباً من كتالوج مفحوص بروابط مثبتة
        // بالتزام (OpenITI CC BY-NC-SA 4.0)، مجموعها الخام 94,292,879
        // بايت، نصوص مؤقتة غير مدققة تدخل المزامنة التلقائية بعد نواة
        // ابن تيمية فمرجع الأقدم مفضل عند التكرار الحرفي. السنن فيها
        // صحيح وضعيف، وكتب المدارس الأخرى موسومة في وصفها لا عقيدة
        // صامتة، وتفسير ابن كثير ناقص موثق والإصابة كثيرة الأخطاء.
        // المحجوبان في الفحص (السلم المرونق OCR وجامع أحكام القرآن
        // الناقص) واللاحقة 31 لم تدخل بعد.
        CatalogBook(
            id: "exp-abu-dawud-sijistani-sunan", title: "سنن أبي داود",
            author: "حديث؛ فيه صحيح وضعيف، يلزم وسم لا حكم صامت — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["سنن أبي داود", "Sunan"],
            files: [CatalogFile(label: "سنن أبي داود", url: "https://raw.githubusercontent.com/OpenITI/0275AH/bcd338b0a4d98cfda90ff189320ddc4142e0f992/data/0275AbuDawudSijistani/0275AbuDawudSijistani.Sunan/0275AbuDawudSijistani.Sunan.JK000142-ara1", expectedBytes: 3123002)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-tirmidhi-sunan", title: "سنن الترمذي",
            author: "حديث وفقه وأحكام الترمذي — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["سنن الترمذي", "Sunan"],
            files: [CatalogFile(label: "سنن الترمذي", url: "https://raw.githubusercontent.com/OpenITI/0300AH/fd63638f690c1989966d9cc7612145fca19d878b/data/0279Tirmidhi/0279Tirmidhi.Sunan/0279Tirmidhi.Sunan.JK000140-ara1.completed", expectedBytes: 3482486)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-nasai-sunan-sughra", title: "سنن النسائي الصغرى",
            author: "حديث — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["سنن النسائي الصغرى", "SunanSughra"],
            files: [CatalogFile(label: "سنن النسائي الصغرى", url: "https://raw.githubusercontent.com/OpenITI/0325AH/515c48147f3da852f6c2a0a8edc3f703a206a335/data/0303Nasai/0303Nasai.SunanSughra/0303Nasai.SunanSughra.JK000130-ara1.mARkdown", expectedBytes: 3246511)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-maja-sunan", title: "سنن ابن ماجه",
            author: "حديث؛ فيه ضعيف وموضوع عند أهل الحديث — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["سنن ابن ماجه", "Sunan"],
            files: [CatalogFile(label: "سنن ابن ماجه", url: "https://raw.githubusercontent.com/OpenITI/0275AH/bcd338b0a4d98cfda90ff189320ddc4142e0f992/data/0273IbnMaja/0273IbnMaja.Sunan/0273IbnMaja.Sunan.JK000141-ara1", expectedBytes: 2289442)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-malik-ibn-anas-muwatta", title: "موطأ مالك",
            author: "حديث وفقه مالكي مبكر؛ رواية الملف تثبت من الترويسة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["موطأ مالك", "Muwatta"],
            files: [CatalogFile(label: "موطأ مالك", url: "https://raw.githubusercontent.com/OpenITI/0200AH/2ed08acc15faa3f8211023528b4d9732b4483db3/data/0179MalikIbnAnas/0179MalikIbnAnas.Muwatta/0179MalikIbnAnas.Muwatta.Shamela0028107-ara1.completed", expectedBytes: 2400174)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-hanbal-usul-sunna", title: "أصول السنة لأحمد",
            author: "عقيدة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["أصول السنة لأحمد", "UsulSunna"],
            files: [CatalogFile(label: "أصول السنة لأحمد", url: "https://raw.githubusercontent.com/OpenITI/0250AH/f696aad3d7ebc3c4fcaf0ef9f8fd6d17df736797/data/0241IbnHanbal/0241IbnHanbal.UsulSunna/0241IbnHanbal.UsulSunna.JK000354-ara1", expectedBytes: 16965)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-nawawi-minhaj-fi-sharh-muslim", title: "شرح النووي على مسلم",
            author: "النووي شافعي وفي الصفات مواضع أشعرية/تأويل؛ شرح لا عقيدة صامتة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["شرح النووي على مسلم", "MinhajFiSharhMuslim"],
            files: [CatalogFile(label: "شرح النووي على مسلم", url: "https://raw.githubusercontent.com/OpenITI/0700AH/392e5507e87835ec4ecde5bb7845010074dea245/data/0676Nawawi/0676Nawawi.MinhajFiSharhMuslim/0676Nawawi.MinhajFiSharhMuslim.JK000137-ara1", expectedBytes: 7315281)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-nawawi-riyad-salihin", title: "رياض الصالحين",
            author: "أخلاق؛ أحاديثه مكررة غالبا — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["رياض الصالحين", "RiyadSalihin"],
            files: [CatalogFile(label: "رياض الصالحين", url: "https://raw.githubusercontent.com/OpenITI/0700AH/392e5507e87835ec4ecde5bb7845010074dea245/data/0676Nawawi/0676Nawawi.RiyadSalihin/0676Nawawi.RiyadSalihin.Shamela0012014-ara1.mARkdown", expectedBytes: 1198023)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-nawawi-taqrib", title: "التقريب للنووي",
            author: "مصطلح — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["التقريب للنووي", "Taqrib"],
            files: [CatalogFile(label: "التقريب للنووي", url: "https://raw.githubusercontent.com/OpenITI/0700AH/392e5507e87835ec4ecde5bb7845010074dea245/data/0676Nawawi/0676Nawawi.Taqrib/0676Nawawi.Taqrib.JK010178-ara1", expectedBytes: 177049)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-kathir-tafsir-quran", title: "تفسير ابن كثير",
            author: "نقص موثق V04P121-123 بحسب الفهرس السابق — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["تفسير ابن كثير", "TafsirQuran"],
            files: [CatalogFile(label: "تفسير ابن كثير", url: "https://raw.githubusercontent.com/OpenITI/0775AH/6abbc68e11b268171fdcd86b571ee6e262edce4c/data/0774IbnKathir/0774IbnKathir.TafsirQuran/0774IbnKathir.TafsirQuran.Shamela0008473-ara1.mARkdown", expectedBytes: 15422327)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qudama-maqdisi-mughni", title: "المغني لابن قدامة",
            author: "فقه حنبلي مقارن شامل — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["المغني لابن قدامة", "Mughni"],
            files: [CatalogFile(label: "المغني لابن قدامة", url: "https://raw.githubusercontent.com/OpenITI/0625AH/b342ddefaa277e3b0e21c1f4cb82be8733d65cf1/data/0620IbnQudamaMaqdisi/0620IbnQudamaMaqdisi.Mughni/0620IbnQudamaMaqdisi.Mughni.JK000154-ara1", expectedBytes: 16399849)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qudama-maqdisi-cumdat-fiqh", title: "عمدة الفقه",
            author: "متن حنبلي قصير للتعليم — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["عمدة الفقه", "CumdatFiqh"],
            files: [CatalogFile(label: "عمدة الفقه", url: "https://raw.githubusercontent.com/OpenITI/0625AH/b342ddefaa277e3b0e21c1f4cb82be8733d65cf1/data/0620IbnQudamaMaqdisi/0620IbnQudamaMaqdisi.CumdatFiqh/0620IbnQudamaMaqdisi.CumdatFiqh.JK000287-ara1", expectedBytes: 275862)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qudama-maqdisi-rawdat-nazir", title: "روضة الناظر",
            author: "أصول حنبلي وفيه منطق — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["روضة الناظر", "RawdatNazir"],
            files: [CatalogFile(label: "روضة الناظر", url: "https://raw.githubusercontent.com/OpenITI/0625AH/b342ddefaa277e3b0e21c1f4cb82be8733d65cf1/data/0620IbnQudamaMaqdisi/0620IbnQudamaMaqdisi.RawdatNazir/0620IbnQudamaMaqdisi.RawdatNazir.JK000156-ara1", expectedBytes: 685526)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qudama-maqdisi-lumcat-ictiqad", title: "لمعة الاعتقاد",
            author: "عقيدة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["لمعة الاعتقاد", "LumcatIctiqad"],
            files: [CatalogFile(label: "لمعة الاعتقاد", url: "https://raw.githubusercontent.com/OpenITI/0625AH/b342ddefaa277e3b0e21c1f4cb82be8733d65cf1/data/0620IbnQudamaMaqdisi/0620IbnQudamaMaqdisi.LumcatIctiqad/0620IbnQudamaMaqdisi.LumcatIctiqad.JK000352-ara1", expectedBytes: 36449)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-rushd-hafid-bidayat-mujtahid", title: "بداية المجتهد",
            author: "ابن رشد مالكي فيلسوف؛ فقه مقارن لا عقيدة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["بداية المجتهد", "BidayatMujtahid"],
            files: [CatalogFile(label: "بداية المجتهد", url: "https://raw.githubusercontent.com/OpenITI/0600AH/b9d1ba7f5ebe8250b4a3df6f4e54d51eb2806b1f/data/0595IbnRushdHafid/0595IbnRushdHafid.BidayatMujtahid/0595IbnRushdHafid.BidayatMujtahid.JK000222-ara1", expectedBytes: 2899321)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-ahmad-abu-naja-hajjawi-zad-mustaqnic", title: "زاد المستقنع",
            author: "متن حنبلي متأخر — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["زاد المستقنع", "ZadMustaqnic"],
            files: [CatalogFile(label: "زاد المستقنع", url: "https://raw.githubusercontent.com/OpenITI/0975AH/377aca6821abe781be15baa7d81abf07cb2aed98/data/0968IbnAhmadAbuNajaHajjawi/0968IbnAhmadAbuNajaHajjawi.ZadMustaqnic/0968IbnAhmadAbuNajaHajjawi.ZadMustaqnic.JK000790-ara1", expectedBytes: 273051)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qayyim-jawziyya-aclam-muwaqqicin", title: "إعلام الموقعين",
            author: "أصول وفتوى — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["إعلام الموقعين", "AclamMuwaqqicin"],
            files: [CatalogFile(label: "إعلام الموقعين", url: "https://raw.githubusercontent.com/OpenITI/0775AH/6abbc68e11b268171fdcd86b571ee6e262edce4c/data/0751IbnQayyimJawziyya/0751IbnQayyimJawziyya.AclamMuwaqqicin/0751IbnQayyimJawziyya.AclamMuwaqqicin.JK000094-ara1", expectedBytes: 4277069)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qayyim-jawziyya-zad-macad", title: "زاد المعاد",
            author: "سيرة وفقه وطب نبوي داخل — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["زاد المعاد", "ZadMacad"],
            files: [CatalogFile(label: "زاد المعاد", url: "https://raw.githubusercontent.com/OpenITI/0775AH/6abbc68e11b268171fdcd86b571ee6e262edce4c/data/0751IbnQayyimJawziyya/0751IbnQayyimJawziyya.ZadMacad/0751IbnQayyimJawziyya.ZadMacad.JK000105-ara1", expectedBytes: 5240666)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qayyim-jawziyya-madarij-salikin", title: "مدارج السالكين",
            author: "تزكية شرح منازل الهروي — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["مدارج السالكين", "MadarijSalikin"],
            files: [CatalogFile(label: "مدارج السالكين", url: "https://raw.githubusercontent.com/OpenITI/0775AH/6abbc68e11b268171fdcd86b571ee6e262edce4c/data/0751IbnQayyimJawziyya/0751IbnQayyimJawziyya.MadarijSalikin/0751IbnQayyimJawziyya.MadarijSalikin.JK000081-ara1", expectedBytes: 3655910)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qayyim-jawziyya-ruh-fi-kalam", title: "الروح لابن القيم",
            author: "قبر وروح؛ روايات تنقد — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الروح لابن القيم", "RuhFiKalam"],
            files: [CatalogFile(label: "الروح لابن القيم", url: "https://raw.githubusercontent.com/OpenITI/0775AH/6abbc68e11b268171fdcd86b571ee6e262edce4c/data/0751IbnQayyimJawziyya/0751IbnQayyimJawziyya.RuhFiKalam/0751IbnQayyimJawziyya.RuhFiKalam.JK000056-ara1", expectedBytes: 898052)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-qayyim-jawziyya-hidayat-hayara", title: "هداية الحيارى",
            author: "ديانات — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["هداية الحيارى", "HidayatHayara"],
            files: [CatalogFile(label: "هداية الحيارى", url: "https://raw.githubusercontent.com/OpenITI/0775AH/6abbc68e11b268171fdcd86b571ee6e262edce4c/data/0751IbnQayyimJawziyya/0751IbnQayyimJawziyya.HidayatHayara/0751IbnQayyimJawziyya.HidayatHayara.JK000089-ara1", expectedBytes: 711340)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-rajab-hanbali-qawacid", title: "قواعد ابن رجب",
            author: "قواعد فقهية حنبلية — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["قواعد ابن رجب", "Qawacid"],
            files: [CatalogFile(label: "قواعد ابن رجب", url: "https://raw.githubusercontent.com/OpenITI/0800AH/5510794124fa4810c19e67582b38260e98b6baea/data/0795IbnRajabHanbali/0795IbnRajabHanbali.Qawacid/0795IbnRajabHanbali.Qawacid.Shamela0021730-ara1.completed", expectedBytes: 1660710)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-rajab-hanbali-jamic-culum-wa-hikam", title: "جامع العلوم والحكم",
            author: "شرح أربعين — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["جامع العلوم والحكم", "JamicCulumWaHikam"],
            files: [CatalogFile(label: "جامع العلوم والحكم", url: "https://raw.githubusercontent.com/OpenITI/0800AH/5510794124fa4810c19e67582b38260e98b6baea/data/0795IbnRajabHanbali/0795IbnRajabHanbali.JamicCulumWaHikam/0795IbnRajabHanbali.JamicCulumWaHikam.JK000071-ara1", expectedBytes: 1740973)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-rajab-hanbali-ahwal-qubur", title: "أهوال القبور",
            author: "قبر؛ روايات — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["أهوال القبور", "AhwalQubur"],
            files: [CatalogFile(label: "أهوال القبور", url: "https://raw.githubusercontent.com/OpenITI/0800AH/5510794124fa4810c19e67582b38260e98b6baea/data/0795IbnRajabHanbali/0795IbnRajabHanbali.AhwalQubur/0795IbnRajabHanbali.AhwalQubur.Shamela0010900-ara1", expectedBytes: 401773)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-sadr-din-ibn-abi-cizz-adhraci-sharh-caqida-tahawiyya", title: "شرح الطحاوية لابن أبي العز",
            author: "حنفي سلفي الاتجاه في الجملة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["شرح الطحاوية لابن أبي العز", "SharhCaqidaTahawiyya"],
            files: [CatalogFile(label: "شرح الطحاوية لابن أبي العز", url: "https://raw.githubusercontent.com/OpenITI/0800AH/5510794124fa4810c19e67582b38260e98b6baea/data/0792SadrDinIbnAbiCizzAdhraci/0792SadrDinIbnAbiCizzAdhraci.SharhCaqidaTahawiyya/0792SadrDinIbnAbiCizzAdhraci.SharhCaqidaTahawiyya.JK000146-ara1", expectedBytes: 1185823)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-cabd-wahhab-thalathat-usul", title: "ثلاثة الأصول",
            author: "عقيدة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["ثلاثة الأصول", "ThalathatUsul"],
            files: [CatalogFile(label: "ثلاثة الأصول", url: "https://raw.githubusercontent.com/OpenITI/1225AH/4ec30fc763750fc1233d3774c4416b28c5c8b886/data/1206IbnCabdWahhab/1206IbnCabdWahhab.ThalathatUsul/1206IbnCabdWahhab.ThalathatUsul.JK006872-ara1", expectedBytes: 25189)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-cabd-wahhab-kashf-shubuhat", title: "كشف الشبهات",
            author: "شبهات — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["كشف الشبهات", "KashfShubuhat"],
            files: [CatalogFile(label: "كشف الشبهات", url: "https://raw.githubusercontent.com/OpenITI/1225AH/4ec30fc763750fc1233d3774c4416b28c5c8b886/data/1206IbnCabdWahhab/1206IbnCabdWahhab.KashfShubuhat/1206IbnCabdWahhab.KashfShubuhat.JK006871-ara1", expectedBytes: 52441)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-cabd-wahhab-qawacid-arbaca", title: "القواعد الأربع",
            author: "عقيدة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["القواعد الأربع", "QawacidArbaca"],
            files: [CatalogFile(label: "القواعد الأربع", url: "https://raw.githubusercontent.com/OpenITI/1225AH/4ec30fc763750fc1233d3774c4416b28c5c8b886/data/1206IbnCabdWahhab/1206IbnCabdWahhab.QawacidArbaca/1206IbnCabdWahhab.QawacidArbaca.JK006873-ara1", expectedBytes: 8694)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-cabd-wahhab-fadl-islam", title: "فضل الإسلام",
            author: "عقيدة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["فضل الإسلام", "FadlIslam"],
            files: [CatalogFile(label: "فضل الإسلام", url: "https://raw.githubusercontent.com/OpenITI/1225AH/4ec30fc763750fc1233d3774c4416b28c5c8b886/data/1206IbnCabdWahhab/1206IbnCabdWahhab.FadlIslam/1206IbnCabdWahhab.FadlIslam.JK006874-ara1", expectedBytes: 112624)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-hajar-casqalani-isaba-fi-tamyiz", title: "الإصابة لابن حجر",
            author: "صحابة؛ ابن حجر شافعي وفيه أقسام مختلف في صحبتهم — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الإصابة لابن حجر", "IsabaFiTamyiz"],
            files: [CatalogFile(label: "الإصابة لابن حجر", url: "https://raw.githubusercontent.com/OpenITI/0875AH/84bcccb29e25e83b29d8a662c20a088d0d278a43/data/0852IbnHajarCasqalani/0852IbnHajarCasqalani.IsabaFiTamyiz/0852IbnHajarCasqalani.IsabaFiTamyiz.JK000533-ara1.mARkdown", expectedBytes: 9762988)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-hajar-casqalani-nuzhat-nazar", title: "نزهة النظر",
            author: "مصطلح — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["نزهة النظر", "NuzhatNazar"],
            files: [CatalogFile(label: "نزهة النظر", url: "https://raw.githubusercontent.com/OpenITI/0875AH/84bcccb29e25e83b29d8a662c20a088d0d278a43/data/0852IbnHajarCasqalani/0852IbnHajarCasqalani.NuzhatNazar/0852IbnHajarCasqalani.NuzhatNazar.Shamela0001565-ara1", expectedBytes: 177401)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-hajar-casqalani-bulugh-maram", title: "بلوغ المرام",
            author: "أحاديث أحكام مكررة — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["بلوغ المرام", "BulughMaram"],
            files: [CatalogFile(label: "بلوغ المرام", url: "https://raw.githubusercontent.com/OpenITI/0875AH/84bcccb29e25e83b29d8a662c20a088d0d278a43/data/0852IbnHajarCasqalani/0852IbnHajarCasqalani.BulughMaram/0852IbnHajarCasqalani.BulughMaram.Shamela0009111-ara1", expectedBytes: 558348)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-hisham-sira-nabawiyya", title: "السيرة النبوية لابن هشام",
            author: "سيرة بلا إسناد كله — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["السيرة النبوية لابن هشام", "SiraNabawiyya"],
            files: [CatalogFile(label: "السيرة النبوية لابن هشام", url: "https://raw.githubusercontent.com/OpenITI/0225AH/07def6018dda1882bb0029a256d624d5eff97be3/data/0213IbnHisham/0213IbnHisham.SiraNabawiyya/0213IbnHisham.SiraNabawiyya.Shamela0023833-ara1.completed", expectedBytes: 2654027)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-ajrum-ajrumiyya", title: "الآجرومية",
            author: "نحو — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["الآجرومية", "Ajrumiyya"],
            files: [CatalogFile(label: "الآجرومية", url: "https://raw.githubusercontent.com/OpenITI/0725AH/1776694f4dc0e984e66c5bb5f91b00833ba23f43/data/0723IbnAjrum/0723IbnAjrum.Ajrumiyya/0723IbnAjrum.Ajrumiyya.Shamela0011371-ara1", expectedBytes: 21326)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-jamal-din-ibn-hisham-sharh-qatr-nada", title: "شرح قطر الندى",
            author: "نحو — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["شرح قطر الندى", "SharhQatrNada"],
            files: [CatalogFile(label: "شرح قطر الندى", url: "https://raw.githubusercontent.com/OpenITI/0775AH/6abbc68e11b268171fdcd86b571ee6e262edce4c/data/0761JamalDinIbnHisham/0761JamalDinIbnHisham.SharhQatrNada/0761JamalDinIbnHisham.SharhQatrNada.JK000007-ara1", expectedBytes: 365360)],
            blockedReason: nil),
        CatalogBook(
            id: "exp-ibn-abi-bakr-zayn-din-razi-mukhtar-sihah", title: "مختار الصحاح",
            author: "معجم — نص OpenITI مؤقت غير مدقق، CC BY-NC-SA 4.0",
            aliases: ["مختار الصحاح", "MukhtarSihah"],
            files: [CatalogFile(label: "مختار الصحاح", url: "https://raw.githubusercontent.com/OpenITI/0675AH/8224be4f76e930bc40b76365473366f5b20c4608/data/0666IbnAbiBakrZaynDinRazi/0666IbnAbiBakrZaynDinRazi.MukhtarSihah/0666IbnAbiBakrZaynDinRazi.MukhtarSihah.JK000107-ara1", expectedBytes: 1540847)],
            blockedReason: nil),
        CatalogBook(
            id: "alam-al-sunnah", title: "أعلام السنة المنشورة",
            author: "حافظ الحكمي",
            aliases: ["أعلام السنة", "الحكمي"],
            files: [],
            blockedReason: "محجوب عاماً: لا مصدر رقمي مشروع كافٍ بترخيص واضح. يمكن إرفاق نسخة مشروعة تملكها PDF محلياً."),
    ]

    /// وسوم مجالات خريطة التغطية لكل كتاب: وصف تنظيمي
    /// للكتاب لا حكم، والمحجوب موسوم ليظهر محجوباً لا تغطية.
    static let domains: [String: [LibraryDomain]] = [
        "quran-tanzil": [.quran],
        "tabari": [.quran],
        "fath-al-bari": [.hadith],
        "bukhari": [.hadith],
        "muslim": [.hadith],
        "tawhid": [.creed],
        "wasitiyah": [.creed],
        "ibn-taymiyyah-bayan-talbis-jahmiyya": [.creed, .sects],
        "ibn-taymiyyah-bughyat-murtad": [.creed, .sects],
        "ibn-taymiyyah-dar-tacarud": [.creed, .sects],
        "ibn-taymiyyah-intisar": [.creed, .sects],
        "ibn-taymiyyah-iqtida-sirat": [.creed, .fiqh],
        "ibn-taymiyyah-istighatha": [.creed, .sects],
        "ibn-taymiyyah-istiqama": [.creed, .sects],
        "ibn-taymiyyah-jamic-masail": [.creed, .fiqh],
        "ibn-taymiyyah-jawab-sahih": [.creed, .sects],
        "ibn-taymiyyah-majmuc-fatawa": [.creed, .fiqh],
        "ibn-taymiyyah-minhaj-sunna": [.creed, .sects],
        "ibn-taymiyyah-mustadrak-cala-majmuc-fatawa": [.creed, .fiqh],
        "ibn-taymiyyah-nubuwwat": [.creed, .sects],
        "ibn-taymiyyah-qawacid-nuraniyya": [.fiqh],
        "ibn-taymiyyah-radd-cala-akhnai": [.fiqh],
        "ibn-taymiyyah-radd-cala-mantiqiyyin": [.creed, .sects],
        "ibn-taymiyyah-radd-cala-shadhili": [.creed, .sects],
        "ibn-taymiyyah-radd-cala-subki": [.fiqh],
        "ibn-taymiyyah-safadiyya": [.creed, .sects],
        "ibn-taymiyyah-sarim-maslul": [.creed, .sects],
        "ibn-taymiyyah-sharh-caqida-isfahaniyya": [.creed, .sects],
        "ibn-taymiyyah-sharh-cumdat-fiqh": [.fiqh],
        "ibn-taymiyyah-tanbih-rajul-caqil": [.creed, .sects],
        "ibn-taymiyyah-tisciniyya": [.creed, .sects],
        "exp-abu-dawud-sijistani-sunan": [.hadith],
        "exp-tirmidhi-sunan": [.hadith],
        "exp-nasai-sunan-sughra": [.hadith],
        "exp-ibn-maja-sunan": [.hadith],
        "exp-malik-ibn-anas-muwatta": [.hadith, .fiqh],
        "exp-ibn-hanbal-usul-sunna": [.creed],
        "exp-nawawi-minhaj-fi-sharh-muslim": [.hadith],
        "exp-nawawi-riyad-salihin": [.hadith, .purification],
        "exp-nawawi-taqrib": [.hadith],
        "exp-ibn-kathir-tafsir-quran": [.quran],
        "exp-ibn-qudama-maqdisi-mughni": [.fiqh],
        "exp-ibn-qudama-maqdisi-cumdat-fiqh": [.fiqh],
        "exp-ibn-qudama-maqdisi-rawdat-nazir": [.fiqh],
        "exp-ibn-qudama-maqdisi-lumcat-ictiqad": [.creed],
        "exp-ibn-rushd-hafid-bidayat-mujtahid": [.fiqh],
        "exp-ibn-ahmad-abu-naja-hajjawi-zad-mustaqnic": [.fiqh],
        "exp-ibn-qayyim-jawziyya-aclam-muwaqqicin": [.fiqh],
        "exp-ibn-qayyim-jawziyya-zad-macad": [.sira, .fiqh],
        "exp-ibn-qayyim-jawziyya-madarij-salikin": [.purification],
        "exp-ibn-qayyim-jawziyya-ruh-fi-kalam": [.afterlife],
        "exp-ibn-qayyim-jawziyya-hidayat-hayara": [.sects, .creed],
        "exp-ibn-rajab-hanbali-qawacid": [.fiqh],
        "exp-ibn-rajab-hanbali-jamic-culum-wa-hikam": [.hadith, .purification],
        "exp-ibn-rajab-hanbali-ahwal-qubur": [.afterlife],
        "exp-sadr-din-ibn-abi-cizz-adhraci-sharh-caqida-tahawiyya": [.creed],
        "exp-ibn-cabd-wahhab-thalathat-usul": [.creed],
        "exp-ibn-cabd-wahhab-kashf-shubuhat": [.creed, .sects],
        "exp-ibn-cabd-wahhab-qawacid-arbaca": [.creed],
        "exp-ibn-cabd-wahhab-fadl-islam": [.creed],
        "exp-ibn-hajar-casqalani-isaba-fi-tamyiz": [.sira],
        "exp-ibn-hajar-casqalani-nuzhat-nazar": [.hadith],
        "exp-ibn-hajar-casqalani-bulugh-maram": [.hadith, .fiqh],
        "exp-ibn-hisham-sira-nabawiyya": [.sira],
        "exp-ibn-ajrum-ajrumiyya": [.language],
        "exp-jamal-din-ibn-hisham-sharh-qatr-nada": [.language],
        "exp-ibn-abi-bakr-zayn-din-razi-mukhtar-sihah": [.language],
        "alam-al-sunnah": [.creed],
    ]
}
