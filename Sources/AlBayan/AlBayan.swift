import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

public struct AlBayanView: View {
    @StateObject private var model = AppModel()
    @State private var pickedVideo: PhotosPickerItem?

    public init() {}

    public var body: some View {
        NavigationStack(path: $model.path) {
            // أول فتح وكل تشغيل: واجهة الذكاء والمحادثة مباشرة،
            // يراسله المستخدم فوراً بلا شاشة مكتبة أو إعداد أو
            // نقرات زائدة. المكتبة والإعدادات أزرار جانبية فيها،
            // والكيبورد والمرسل والصوت حاضرون، وحالة تحميل
            // القرآن والكتب شريط صغير لا يحجب المحادثة.
            ConversationView(model: model)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .library: LibraryView(model: model)
                    case .settings: SettingsView(model: model)
                    case .conversation: ConversationView(model: model)
                    case .web: ExternalWebView(model: model)
                    case .catalogBook(let id): CatalogBookView(model: model, bookID: id)
                    case .legacyBook(let id): LegacyBookView(model: model, bookID: id)
                    case .passage(let passage): PassageView(model: model, passage: passage)
                    }
                }
        }
        .safeAreaInset(edge: .bottom) {
            if !model.path.isEmpty { CommandBar(model: model) }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .onChange(of: model.path) { _, _ in model.activeKeyboardID = nil }
        .fileImporter(
            isPresented: $model.importing,
            allowedContentTypes: model.importingVideo
                ? [.movie, .video, .mpeg4Movie, .quickTimeMovie]
                : [.pdf],
            allowsMultipleSelection: !model.importingVideo) { outcome in
            if case .success(let urls) = outcome {
                if model.importingVideo {
                    if let url = urls.first {
                        // نسخ مؤقت داخل نطاق الأمان ثم تحليل محلي.
                        let scoped = url.startAccessingSecurityScopedResource()
                        let copy = FileManager.default.temporaryDirectory
                            .appendingPathComponent(
                                "sheikh-video-\(UUID().uuidString).\(url.pathExtension.isEmpty ? "mov" : url.pathExtension)")
                        do {
                            try FileManager.default.copyItem(at: url, to: copy)
                            if scoped { url.stopAccessingSecurityScopedResource() }
                            model.analyzeLocalVideo(copy)
                        } catch {
                            if scoped { url.stopAccessingSecurityScopedResource() }
                            model.noteVideoImportFailure(error)
                        }
                    }
                } else {
                    Task { @MainActor in
                        for url in urls { await model.store.importPDF(url, category: model.importCategory) }
                    }
                }
            }
            model.importingVideo = false
        }
        .photosPicker(isPresented: $model.importingVideoPhotos,
                      selection: $pickedVideo, matching: .videos)
        .onChange(of: pickedVideo) { _, item in
            guard let item else { return }
            pickedVideo = nil
            Task { @MainActor in
                do {
                    if let file = try await item.loadTransferable(
                        type: SheikhVideoFile.self) {
                        model.analyzeLocalVideo(file.url)
                    }
                } catch {
                    model.noteVideoImportFailure(error)
                }
            }
        }
        .confirmationDialog(
            "حذف «\(model.pendingDelete?.title ?? "")» من هذا الجهاز؟",
            isPresented: Binding(get: { model.pendingDelete != nil },
                                 set: { if !$0 { model.pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("نعم، احذف", role: .destructive) { model.confirmDelete() }
            Button("إلغاء", role: .cancel) { model.pendingDelete = nil }
        } message: {
            Text("لا حذف صامتاً. يمكن تنزيل الكتاب مجدداً أو استبدال طبعته لاحقاً.")
        }
        .confirmationDialog(
            "حذف هذه الصفحة من نسختك المحلية؟",
            isPresented: Binding(get: { model.pendingPassageHide != nil },
                                 set: { if !$0 { model.pendingPassageHide = nil } }),
            titleVisibility: .visible
        ) {
            Button("نعم، أخفِ هذا المقطع", role: .destructive) { model.confirmHidePassage() }
            Button("إلغاء", role: .cancel) { model.pendingPassageHide = nil }
        } message: {
            if let passage = model.pendingPassageHide {
                Text("\(passage.bookTitle) — \(passage.locator)\nمعرف المقطع: \(passage.id)\n\(String(passage.text.prefix(300)))\nإخفاء محلي قابل للتراجع، لا تحريف للمصدر.")
            }
        }
    }
}

/// مؤشر تفاعل متحرك بحالة حقيقية جارية فقط؛ يختفي عند الخمول أو
/// الانتهاء أو الخطأ، فلا يدّعي تفكيراً أو بحثاً لا يحدث.
struct SheikhActivityView: View {
    @ObservedObject var model: AppModel
    @State private var pulsing = false

    var body: some View {
        if let activity = model.displayActivity {
            HStack(spacing: 8) {
                ProgressView()
                Image(systemName: activity.symbol)
                Text(activity.label).bold()
                Circle()
                    .fill(Color.black.opacity(0.55))
                    .frame(width: 8, height: 8)
                    .scaleEffect(pulsing ? 1.5 : 0.7)
                    .opacity(pulsing ? 1 : 0.4)
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(white: 0.95), in: Capsule())
            .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true),
                       value: pulsing)
            .onAppear { pulsing = true }
            .accessibilityLabel(activity.label)
        }
    }
}

/// شريط أمر في كل شاشة عدا المحادثة (لها مرسِلها الواحد)، ليعرف «هذه الصفحة» من سجل الحالة.
private struct CommandBar: View {
    @ObservedObject var model: AppModel
    @State private var command = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
            SheikhActivityView(model: model)
            if model.voice.isLiveCall || model.voice.errorMessage != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if model.voice.isLiveCall {
                        Text(model.voice.statusText).bold()
                        if model.voice.isSpeaking, !model.voice.spokenText.isEmpty {
                            Text(model.voice.spokenText).lineLimit(3)
                        }
                        if model.voice.isListening, !model.voice.transcript.isEmpty {
                            Text(model.voice.transcript)
                        }
                    }
                    if let error = model.voice.errorMessage {
                        Text(error).foregroundStyle(.red).bold()
                    }
                }
                .font(.caption)
            }
            HStack {
            if model.voice.isLiveCall {
                if model.voice.isSpeaking {
                    Button("قاطع") { model.voice.stopSpeaking() }
                }
                Button("أنهِ المكالمة", role: .destructive) { model.voice.endLiveCall() }
            } else {
                Button("ابدأ المكالمة الحية") { model.voice.startLiveCall() }
                    .disabled(model.voice.state == .thinking || model.voice.isListening)
                Button(model.voice.isListening ? "انتهيت" : "تكلّم") {
                    if model.voice.isListening { model.voice.stopListening() }
                    else { model.voice.startListening() }
                }
                if model.voice.isSpeaking {
                    Button("قاطع") { model.voice.stopSpeaking() }
                }
            }
            if model.lastHidden != nil {
                Button("تراجع") { model.undoHide() }
            }
            }
            }
            .padding(.horizontal, 8)
            SheikhTextField(model: model, placeholder: "أمر: افتح البخاري، احذف هذه الصفحة…",
                            text: $command, onSearchBooks: execute, onSubmit: execute)
        }
        .font(.caption)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func execute() {
        let text = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        command = ""
        Task { await model.handle(text) }
    }
}

private struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        List {
            Section("بحث الويب والمكتبة") {
                Toggle("بحث الويب (Tavily) للوقائع",
                       isOn: $model.webSearchEnabled)
                Text(model.webSearchEnabled
                     ? "مشغّل: الوقائع من الويب بمصادر، والدين من كتبك فقط، وإن فشل الويب رجعت لكتبك فوراً."
                     : "متوقف بأمرك: لا طلب Tavily إطلاقاً، والجواب من العقل والكتب فقط.")
                    .font(.caption)
                Text(model.store.libraryStateText).font(.caption)
                if model.store.isSyncing {
                    ProgressView()
                } else {
                    Button("أعد مزامنة المكتبة الآن") {
                        Task { await model.store.installAllAvailable() }
                    }
                }
            }
            Section("شيخ") {
                Text("مسلم سني سلفي، دينه وعقيدته من القرآن وكتبك المضافة فقط لا الويب، يدافع عن التوحيد والسنة والصحابة رضي الله عنهم وأمهات المؤمنين والأنبياء عليهم السلام ورموز الدين، ولا يسبهم ولا يطعن فيهم ولا يكرر ألفاظ السب المعادية أبداً.")
                Text("عقل خاص في الكود: محلل عربي وTF-IDF وحالة تطبيق وأفعال منظمة، وفوقها نواة عصبية خاصة درّبناها من الصفر (1,213,377 معاملاً، لا مليار ولا نموذج لغوي ضخم) للقصد والموضوع والتوجيه وترتيب الأدلة فقط، بلا نموذج خارجي ولا توليد آيات أو أحكام. فهمه الحر أضيق من نموذج لغوي؛ قوته القرآن والكتب والتحقق والتحكم.")
                Button("المحادثة والصوت") { Task { await model.perform(.openConversation) } }
                Button("المكتبة") { Task { await model.perform(.openLibrary) } }
                Button("الويب للوقائع والأشخاص") { Task { await model.perform(.openWeb) } }
            }
            Section("النواة العصبية الخاصة") {
                Text(model.neural.progressText).font(.caption)
                Text(SheikhExternalMemory.shared.summaryText)
                    .font(.caption)
                Text(SheikhVisualMemory.shared.summaryText)
                    .font(.caption)
                Text("تتدرب وحدها على جهازك والتطبيق مفتوح وخامل فقط، دورة بعد دورة بلا نهاية محددة: من عقد كتبك المحمّلة وتصحيحاتك الصريحة، وتقبل الدفعة فقط إن لم تفسد مجسّاتها الذهبية وإلا رجعت الأوزان، وتحفظ تقدمها ببصمة ونسخة احتياطية لتستأنف من حيث وقفت بعد الإغلاق والفتح. تتوقف عند تفاعلك أو حرارة الجهاز أو ضعف البطارية أو زر الإيقاف المؤقت. ادعاءات الجماعات والشبهات والمقاطع تتعلمها في ذاكرة خارجية معزولة بمصادرها وتواريخها وتقيس كل ادعاء إلى قرآنك وكتبك (وافقت/خالفت/لم يثبت/لم أجده) وتعيد قياس القديم خاملاً، فلا تصير عقيدة ولا دليلاً ولا أوزاناً دينية. لا تدربت على نص القرآن، ولا تعمل والتطبيق مغلق لأن iPadOS يوقفه.")
                    .font(.caption)
                if let reason = model.neural.learningPauseReason {
                    Text(reason).font(.caption)
                }
                Button(model.neural.learningEnabled
                       ? "إيقاف مؤقت للتدريب الذاتي"
                       : "استئناف التدريب الذاتي") {
                    if model.neural.learningEnabled {
                        model.neural.pauseLearning()
                    } else {
                        model.neural.resumeLearning()
                    }
                }
                Toggle("التعلّم على الجهاز عند الخمول",
                       isOn: Binding(get: { model.neural.learningEnabled },
                                     set: { model.neural.learningEnabled = $0 }))
            }
            Section("القرآن الكريم") {
                Text(model.quran.statusText).font(.caption)
                Text(Catalog.quranDisclosure).font(.caption)
                if case .downloading = model.quran.state {
                    ProgressView()
                } else {
                    Button(model.quran.isReady
                           ? "أعد تنزيل القرآن والتحقق من بصمته"
                           : "نزّل القرآن الآن") {
                        Task { await model.quran.retry() }
                    }
                }
            }
            Section("الكتب المختارة") {
                Text("عند كل فتح تُزامَن المكتبة تلقائياً في الخلفية: القرآن أولاً ثم كل كتاب متاح قانوناً وغير مثبت، كتاباً بعد كتاب، والمثبت لا يعاد والمحذوف بطلبك لا يعود صامتاً. أول مرة تحتاج اتصالاً وقد تطول، ثم العمل دون اتصال. كل نص مرشح موسوم: نص رقمي مؤقت غير مدقق، ليس الطبعة المطبوعة المرشحة. العزو: OpenITI، الترخيص CC BY-NC-SA 4.0.")
                    .font(.caption)
                if let syncStatus = model.store.syncStatus {
                    Text(syncStatus).font(.caption)
                }
                Button("نزّل كل المتاح قانوناً الآن") {
                    Task { await model.store.installAllAvailable() }
                }
                ForEach(Catalog.books) { book in
                    Button {
                        Task { await model.perform(.openCatalogBook(book.id)) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(book.title).foregroundStyle(.primary)
                            Text(state(book)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("حدود صريحة") {
                Text(Catalog.quranDisclosure).font(.caption)
                Text("المكالمة الحية بلا لمس بعد بدئها: استماع، فبحث في الكتب، فنطق، فعودة للاستماع. الميكروفون مغلق أثناء كلام الجهاز حتى لا يقاطع نفسه، فالمقاطعة حينها بزر.")
                    .font(.caption)
                Text("الويب معزول للوقائع والأشخاص والقوانين بمصادر وروابط وتاريخ، لا يدخل المكتبة ولا يُقتبس دليلاً؛ الدين والحلال والحرام من القرآن وكتبك المضافة وحدها.")
                    .font(.caption)
                Text("فيديو محلي من +: تحليل على جهازك وحده بإطارات عند تغير المشهد ونص ظاهر وتصنيف مشهد وصوت وتفريغ عربي بتوقيتات وخط زمني، بلا نموذج رؤية خارجي ولا تعرف على وجه؛ هوية المتكلم من اسمه في الكلام أو الكتابة أو بيانات المقطع أو منك، وإن تعددت قال لم يثبت. رابط YouTube وحده مشغل رسمي وبيانات عامة وبحث نص رسمي خارج المنصة، بلا تنزيل صوت أو ترجمة ولا ادعاء مشاهدة.")
                    .font(.caption)
                Text("التحكم داخل التطبيق فقط بأفعال معلنة، لا بنظام iPad.")
                    .font(.caption)
            }
            if let message = model.store.message { Section { Text(message) } }
        }
        .navigationTitle("الإعدادات")
    }

    private func state(_ book: CatalogBook) -> String {
        if book.id == "quran-tanzil" { return model.quran.statusText }
        if let reason = book.blockedReason { return reason }
        if let status = model.store.status[book.id] { return status }
        if let info = model.store.installed[book.id] {
            return "مثبت محلياً: \(SheikhEntityPolicy.counted(info.chunkCount, one: "مقطع واحد", two: "مقطعان", few: "مقاطع", many: "مقطعاً", hundred: "مقطع")). نص رقمي مؤقت غير مدقق."
        }
        if model.store.explicitlyDeleted.contains(book.id) {
            return "حذفته بطلبك؛ لن يعود تلقائياً، وتنزيل يدوي صريح يعيده."
        }
        return "غير منزّل بعد؛ ستزامنه المزامنة التلقائية عند الفتح."
    }
}

private struct LibraryView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        List {
            if let syncStatus = model.store.syncStatus {
                Section("مزامنة المكتبة التلقائية") {
                    Text(syncStatus).font(.caption)
                }
            }
            Section("القرآن أولاً، ثم الكتب المختارة — نصوصها الرقمية مؤقتة غير مدققة") {
                ForEach(Catalog.books) { book in
                    VStack(alignment: .leading, spacing: 6) {
                        Button(book.title) { Task { await model.perform(.openCatalogBook(book.id)) } }
                        Text(book.id == "quran-tanzil" || book.isBlocked
                             ? book.author
                             : "\(book.author) — OpenITI، CC BY-NC-SA 4.0، ليست الطبعة المطبوعة المرشحة.")
                            .font(.caption).foregroundStyle(.secondary)
                        if book.id == "quran-tanzil" {
                            Text(model.quran.statusText)
                                .font(.caption).foregroundStyle(.secondary)
                            if case .downloading = model.quran.state {
                                ProgressView()
                            } else if !model.quran.isReady {
                                Button("نزّل القرآن الآن") {
                                    Task { await model.quran.retry() }
                                }
                            }
                        } else if let reason = book.blockedReason {
                            Text(reason).font(.caption).foregroundStyle(.red)
                        } else if model.store.busy.contains(book.id) {
                            ProgressView()
                            Text(model.store.status[book.id] ?? "يعمل…").font(.caption)
                        } else if model.store.installed[book.id] == nil {
                            if model.store.explicitlyDeleted.contains(book.id) {
                                Text("حذفته بطلبك؛ لن يعود تلقائياً.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Button("نزّل وفهرس") { Task { await model.store.install(book) } }
                            if let status = model.store.status[book.id] {
                                Text(status).font(.caption).foregroundStyle(.red)
                            }
                        } else {
                            Button("حذف / استبدال لاحقاً", role: .destructive) {
                                model.pendingDelete = DeleteRequest(
                                    id: "catalog-\(book.id)", title: book.title,
                                    catalogID: book.id, legacyID: nil)
                            }
                        }
                    }
                }
            }
            legacySection("كتبك المعتمدة PDF", category: .trusted)
            legacySection("خانة الكتب المعادية", category: .hostile)
        }
        .navigationTitle("المكتبة")
    }

    @ViewBuilder
    private func legacySection(_ title: String, category: BookCategory) -> some View {
        Section(title) {
            let books = model.store.books.filter { $0.effectiveCategory == category }
            if books.isEmpty { Text("لا كتب هنا بعد.") }
            ForEach(books) { book in
                HStack {
                    Button(book.title) { Task { await model.perform(.openLegacyBook(book.id)) } }
                    Spacer()
                    Button("حذف", role: .destructive) {
                        model.pendingDelete = DeleteRequest(
                            id: "legacy-\(book.id)", title: book.title,
                            catalogID: nil, legacyID: book.id)
                    }
                }
            }
            Button(category == .trusted ? "إضافة كتاب معتمد PDF" : "إرفاق كتاب معادٍ PDF") {
                Task { await model.perform(.requestImport(category)) }
            }
        }
    }
}

private struct CatalogBookView: View {
    @ObservedObject var model: AppModel
    let bookID: String
    @State private var chunks: [StoredChunk] = []
    @State private var pageText = ""
    @State private var note: String?

    private var book: CatalogBook? { Catalog.books.first { $0.id == bookID } }

    var body: some View {
        List {
            if let book {
                Section {
                    Text(book.author)
                    if book.id == "quran-tanzil" {
                        Text(model.quran.statusText).font(.caption)
                        Text(Catalog.quranDisclosure).font(.caption)
                        if case .downloading = model.quran.state {
                            ProgressView()
                        } else {
                            Button(model.quran.isReady
                                   ? "أعد تنزيل القرآن والتحقق من بصمته"
                                   : "نزّل القرآن الآن") {
                                Task { await model.quran.retry() }
                            }
                        }
                        Text("اسأل شيخ في المحادثة: «هات آية عن الصبر» أو «سورة البقرة آية 255»، فيعرضها حرفياً بسورة ورقم.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if !book.isBlocked {
                        Text("نص رقمي مؤقت غير مدقق من OpenITI، CC BY-NC-SA 4.0. ليس الطبعة المطبوعة المرشحة، وصفحاته صفحات المصدر الرقمي.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if book.id == "quran-tanzil" {
                        EmptyView()
                    } else if let reason = book.blockedReason {
                        Text(reason).foregroundStyle(.red)
                    } else if model.store.installed[book.id] == nil {
                        if model.store.busy.contains(book.id) { ProgressView() }
                        Text(model.store.status[book.id] ?? "غير منزّل بعد.").font(.caption)
                        Button("نزّل وفهرس الآن") { Task { await model.store.install(book) } }
                            .disabled(model.store.busy.contains(book.id))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            SheikhTextField(model: model, placeholder: "صفحة رقمية",
                                            text: $pageText, showsReligiousStrip: false,
                                            onSubmit: { openPage(book) })
                                .listRowInsets(EdgeInsets())
                            Button("افتح") { openPage(book) }
                        }
                        if let note { Text(note).font(.caption).foregroundStyle(.red) }
                    }
                }
                ForEach(chunks.filter { !model.store.hiddenPassageIDs.contains($0.id) }, id: \.id) { chunk in
                    Button {
                        Task { await model.perform(.openPassage(display(book, chunk))) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(chunk.heading.isEmpty ? chunk.locator : chunk.heading)
                                .font(.caption.bold()).foregroundStyle(.secondary)
                            Text(String(chunk.text.prefix(220))).foregroundStyle(.primary)
                        }
                    }
                }
                if model.store.installed[book.id] != nil {
                    Button("حمّل مقاطع أخرى") {
                        Task {
                            chunks += await model.store.loadChunks(bookID: book.id, skip: chunks.count)
                        }
                    }
                }
            } else {
                Text("كتاب غير معروف.")
            }
        }
        .navigationTitle(book?.title ?? "كتاب")
        .task(id: model.store.installed[bookID]?.chunkCount) {
            if model.store.installed[bookID] != nil, chunks.isEmpty {
                chunks = await model.store.loadChunks(bookID: bookID, skip: 0)
                model.registerVisible(chunks.map { "passage:\($0.id)" })
            }
        }
    }

    private func openPage(_ book: CatalogBook) {
        Task {
            guard let page = Int(pageText.trimmingCharacters(in: .whitespaces)),
                  let chunk = await model.store.chunk(bookID: book.id, digitalPage: page)
            else { note = "لم أجد هذه العلامة في المصدر."; return }
            await model.perform(.openPassage(display(book, chunk)))
        }
    }

    private func display(_ book: CatalogBook, _ chunk: StoredChunk) -> DisplayPassage {
        DisplayPassage(id: chunk.id, bookID: book.id, bookTitle: book.title,
                       locator: chunk.locator, heading: chunk.heading, text: chunk.text,
                       category: .trusted, provisional: true)
    }
}

private struct LegacyBookView: View {
    @ObservedObject var model: AppModel
    let bookID: UUID

    var body: some View {
        List {
            if let book = model.store.books.first(where: { $0.id == bookID }) {
                ForEach(book.passages) { passage in
                    Button {
                        Task {
                            await model.perform(.openPassage(DisplayPassage(
                                id: passage.id.uuidString, bookID: book.id.uuidString,
                                bookTitle: book.title, locator: "صفحة PDF \(passage.page)",
                                heading: "", text: passage.text,
                                category: book.effectiveCategory, provisional: false)))
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text("صفحة PDF \(passage.page)").font(.caption.bold())
                            Text(String(passage.text.prefix(220))).foregroundStyle(.primary)
                        }
                    }
                }
            } else { Text("الكتاب غير موجود.") }
        }
        .navigationTitle(model.store.books.first { $0.id == bookID }?.title ?? "كتاب")
    }
}

private struct PassageView: View {
    @ObservedObject var model: AppModel
    let passage: DisplayPassage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(passage.bookTitle) — \(passage.locator)").font(.headline)
                if !passage.heading.isEmpty { Text(passage.heading).font(.subheadline) }
                if !passage.heading.isEmpty,
                   passage.bookID != "quran-tanzil" {
                    Text(passage.heading)
                        .font(.caption2).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                if passage.bookID == "quran-tanzil" {
                    Text(QuranStore.attribution)
                        .font(.caption).foregroundStyle(.secondary)
                } else if passage.provisional {
                    Text("نص رقمي مؤقت غير مدقق، ليس الطبعة المطبوعة المرشحة. OpenITI، CC BY-NC-SA 4.0.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if passage.category == .hostile {
                    Text("من خانة الكتب المعادية: لا يُعتمد دليلاً، للفحص والرد من المعتمدة فقط.")
                        .font(.headline).foregroundStyle(.red)
                }
                // المعادي يوصف محايداً إن حمل إساءة إلى محمي،
                // فلا يتكرر لفظ سبّه عرضاً ولا نطقاً.
                Text(passage.category == .hostile
                     ? SheikhGuard.sanitizeHostileDisplay(
                        passage.fullText ?? passage.text)
                     : (passage.fullText ?? passage.text))
                    .textSelection(.enabled)
                HStack {
                    Button("استمع") {
                        model.voice.speak(passage.category == .hostile
                            ? SheikhGuard.sanitizeHostileDisplay(
                                passage.fullText ?? passage.text)
                            : (passage.fullText ?? passage.text))
                    }
                    Button("أوقف الصوت") { model.voice.stopSpeaking() }
                    Button("رجوع") { Task { await model.perform(.back) } }
                    if passage.bookID != "quran-tanzil" {
                        Button("احذف هذه الصفحة من نسختي", role: .destructive) {
                            model.pendingPassageHide = passage
                        }
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
        .navigationTitle("مقطع")
    }
}

/// صورة شيخ أعلى الوسط كالصورة المطلوبة: وجه هادئ وثوب بيج،
/// مرسومة بأشكال SwiftUI لأن لا صورة مرفقة داخل الحزمة.
private struct SheikhAvatar: View {
    var body: some View {
        ZStack {
            Capsule()
                .fill(Color(red: 0.91, green: 0.85, blue: 0.74))
                .frame(width: 46, height: 34)
                .offset(y: 14)
            Circle()
                .fill(Color(red: 0.98, green: 0.90, blue: 0.81))
                .frame(width: 34, height: 34)
                .offset(y: -6)
            Circle().fill(Color.black.opacity(0.75))
                .frame(width: 3.5, height: 3.5).offset(x: -7, y: -8)
            Circle().fill(Color.black.opacity(0.75))
                .frame(width: 3.5, height: 3.5).offset(x: 7, y: -8)
            Circle()
                .trim(from: 0.15, to: 0.42)
                .stroke(Color.black.opacity(0.6),
                        style: StrokeStyle(lineWidth: 1.6,
                                           lineCap: .round))
                .frame(width: 13, height: 13)
                .rotationEffect(.degrees(90))
                .offset(y: -4)
        }
        .frame(width: 56, height: 56)
        .background(Color.white, in: Circle())
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 2)
        .accessibilityLabel("شيخ")
    }
}

private struct ConversationView: View {
    @ObservedObject var model: AppModel
    @State private var input = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(model.messages) { message in
                            bubble(message)
                                .id(message.id)
                        }
                        SheikhActivityView(model: model)
                            .id("activity")
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: 860, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: model.messages.count) { _, _ in
                    if let last = model.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                .onChange(of: model.displayActivity?.label) { _, label in
                    if label != nil {
                        withAnimation { proxy.scrollTo("activity", anchor: .bottom) }
                    }
                }
                .onAppear {
                    if let last = model.messages.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }

            if let videoID = model.playingVideoID {
                YouTubePlayerView(videoID: videoID,
                                  title: model.playingVideoTitle) {
                    model.playingVideoID = nil
                    model.playingVideoTitle = nil
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
            if let progress = model.videoProgress {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(model.videoStatus ?? "أحلل المقطع على جهازك…")
                            .font(.callout.bold())
                        Spacer(minLength: 0)
                        Button("إلغاء التحليل", role: .destructive) {
                            model.cancelVideoAnalysis()
                        }
                        .font(.callout)
                    }
                    ProgressView(value: progress)
                    Text("التحليل على جهازك وحده: إطارات ونص ظاهر وكلام عربي بتوقيتات وتصنيف صوت، بلا تعرف على وجه وبلا إرسال المقطع لأحد.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(white: 0.97),
                            in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal, 16)
                .padding(.top, 6)
            }
            loadingBanner
            callPanel
            // حقل «مراسلة» بيضاوي واحد أسفل الوسط فيه + وميكروفون،
            // وكيبورد CivilBoard كامل العرض يظهر فقط عند لمس الحقل.
            SheikhTextField(model: model, placeholder: "مراسلة",
                            text: $input, vertical: true, pill: true,
                            onSearchBooks: send,
                            onSubmit: send, sendDisabled: false)
                .padding(.top, 6)
                .padding(.bottom, model.activeKeyboardID == nil ? 14 : 0)
        }
        // خلفية بيضاء مائلة للرمادي الفاتح جداً كاللقطة.
        .background(Color(white: 0.985))
        .environment(\.colorScheme, .light)
        .toolbar(.hidden, for: .navigationBar)
    }

    /// أعلى الوسط صورة شيخ واسمه، «اتصال» أعلى اليسار، وزر
    /// محادثة جديدة أعلى اليمين. لا أشرطة ولا أزرار مزدحمة؛
    /// المكتبة والإعدادات داخل + في حقل المراسلة.
    private var header: some View {
        ZStack {
            HStack(spacing: 10) {
                if !model.path.isEmpty {
                    Button {
                        Task { await model.perform(.back) }
                    } label: {
                        Image(systemName: "chevron.forward")
                            .font(.body.bold())
                            .frame(width: 40, height: 40)
                            .background(Color.white, in: Circle())
                            .shadow(color: Color.black.opacity(0.08),
                                    radius: 8, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("رجوع")
                }
                Button {
                    input = ""
                    model.newConversation()
                } label: {
                    HStack(spacing: 6) {
                        Text("محادثة جديدة")
                        Image(systemName: "square.and.pencil")
                    }
                    .font(.callout)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color.white, in: Capsule())
                    .shadow(color: Color.black.opacity(0.08),
                            radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                if model.voice.isLiveCall {
                    Button {
                        model.voice.endLiveCall()
                    } label: {
                        HStack(spacing: 6) {
                            Text("أنهِ الاتصال")
                            Image(systemName: "phone.down.fill")
                        }
                        .font(.callout.bold())
                        .foregroundStyle(.red)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.white, in: Capsule())
                        .shadow(color: Color.black.opacity(0.08),
                                radius: 8, y: 2)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        model.voice.startLiveCall()
                    } label: {
                        HStack(spacing: 6) {
                            Text("اتصال")
                            Image(systemName: "phone.fill")
                        }
                        .font(.callout)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.white, in: Capsule())
                        .shadow(color: Color.black.opacity(0.08),
                                radius: 8, y: 2)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.voice.state == .thinking
                              || model.voice.isListening)
                }
            }
            VStack(spacing: 2) {
                SheikhAvatar()
                Text("شيخ")
                    .font(.callout.bold())
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
                    .background(Color.white, in: Capsule())
                    .shadow(color: Color.black.opacity(0.06),
                            radius: 6, y: 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    /// حالة تحميل القرآن والكتب سطر صغير هادئ فوق المراسلة:
    /// لا يحجب المحادثة، والفشل بخطأ وزر إعادة.
    @ViewBuilder
    private var loadingBanner: some View {
        let busyBooks = Catalog.books.filter {
            model.store.busy.contains($0.id)
        }
        let downloading: Bool = {
            if case .downloading = model.quran.state { return true }
            return false
        }()
        let failed: Bool = {
            if case .failed = model.quran.state { return true }
            return false
        }()
        if downloading || failed || !busyBooks.isEmpty {
            HStack(spacing: 8) {
                if downloading { ProgressView() }
                VStack(alignment: .leading, spacing: 2) {
                    if downloading || failed {
                        Text(model.quran.statusText)
                    }
                    ForEach(busyBooks) { book in
                        Text(model.store.status[book.id]
                             ?? "ينزّل \(book.title)…")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if failed {
                    Button("أعد تنزيل القرآن") {
                        Task { await model.quran.retry() }
                    }
                    .font(.caption.bold())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    /// حالة المكالمة ونص الكلام والخطأ، بطاقة بيضاء هادئة فقط
    /// أثناء المكالمة أو الاستماع أو النطق أو الخطأ.
    @ViewBuilder
    private var callPanel: some View {
        if model.voice.isLiveCall || model.voice.isListening
            || model.voice.isSpeaking || model.voice.errorMessage != nil {
            VStack(alignment: .leading, spacing: 6) {
                if model.voice.isLiveCall || model.voice.isListening
                    || model.voice.isSpeaking {
                    HStack(spacing: 8) {
                        Image(systemName: model.voice.isListening ? "ear"
                              : model.voice.isSpeaking ? "speaker.wave.2" : "phone")
                        Text(model.voice.statusText).bold()
                        Spacer(minLength: 0)
                        if model.voice.isSpeaking {
                            Button("قاطع") { model.voice.stopSpeaking() }
                        }
                        if model.voice.isLiveCall {
                            Button("أنهِ", role: .destructive) {
                                model.voice.endLiveCall()
                            }
                        } else if model.voice.isListening {
                            Button("انتهيت") { model.voice.stopListening() }
                        }
                    }
                    .font(.callout)
                }
                if model.voice.isSpeaking, !model.voice.spokenText.isEmpty {
                    Text(model.voice.spokenText).lineLimit(4)
                }
                if model.voice.isListening {
                    Text(model.voice.transcript.isEmpty
                         ? "تكلّم يا شيخ، واسكت نحو ثانية فيرد عليك."
                         : model.voice.transcript)
                        .foregroundStyle(.secondary)
                }
                if let error = model.voice.errorMessage {
                    Text(error).foregroundStyle(.red).bold()
                }
            }
            .font(.callout)
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(white: 0.97),
                        in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18)
                .stroke(Color.black.opacity(0.06), lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // سؤال جديد أثناء جواب جارٍ يفوز بجيل الطلب في Control.
        guard !text.isEmpty else { return }
        input = ""
        model.activeKeyboardID = nil
        Task { await model.handle(text) }
    }

    /// رسائل كاللقطة المطلوبة: شيخ رمادية فاتحة إلى يمين
    /// الشاشة، والمستخدم زرقاء فاتحة إلى يسارها، بنص عربي
    /// كبير وحواف مستديرة. الأدلة بطاقات بيضاء داخل فقاعة شيخ.
    @ViewBuilder
    private func bubble(_ message: ChatMessage) -> some View {
        if message.isUser {
            VStack(alignment: .trailing, spacing: 4) {
                HStack {
                    Spacer(minLength: 110)
                    Text(message.text)
                        .font(.title3)
                        .foregroundStyle(.black)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(6)
                        .textSelection(.enabled)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(Color(red: 0.78, green: 0.87, blue: 0.98),
                                    in: RoundedRectangle(cornerRadius: 28))
                }
                messageActions(message)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(message.text)
                            .font(.title3)
                            .foregroundStyle(.black)
                            .multilineTextAlignment(.leading)
                            .lineSpacing(6)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(message.passages) { passage in
                            passageButton(passage)
                        }
                        if !message.morePassages.isEmpty {
                            DisclosureGroup(
                                "المزيد من الأدلة (\(message.morePassages.count))") {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(message.morePassages) { passage in
                                        passageButton(passage)
                                    }
                                }
                                .padding(.top, 8)
                            }
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        }
                        if !message.externalRecords.isEmpty {
                            ForEach(Array(message.externalRecords.prefix(3))) { record in
                                recordRow(record)
                            }
                            if message.externalRecords.count > 3 {
                                DisclosureGroup(
                                    "بقية المصادر (\(message.externalRecords.count - 3))") {
                                    VStack(alignment: .leading, spacing: 10) {
                                        ForEach(Array(message.externalRecords.dropFirst(3))) { record in
                                            recordRow(record)
                                        }
                                    }
                                    .padding(.top, 8)
                                }
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            }
                        }
                        if !message.hostilePassages.isEmpty {
                            DisclosureGroup(
                                "تحذير: نصوص في الخانة المعادية لا تُعتمد دليلاً") {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(message.hostilePassages) { passage in
                                        passageButton(passage)
                                    }
                                }
                                .padding(.top, 8)
                            }
                            .font(.callout)
                            .foregroundStyle(.red)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .background(Color(white: 0.93),
                                in: RoundedRectangle(cornerRadius: 28))
                    Spacer(minLength: 56)
                }
                messageActions(message)
            }
        }
    }

    /// أيقونات صغيرة رمادية تحت الفقاعة كاللقطة، للنسخ
    /// والمشاركة فقط لأنهما يعملان فعلاً؛ لا أزرار زينة.
    private func messageActions(_ message: ChatMessage) -> some View {
        HStack(spacing: 18) {
            Button {
                UIPasteboard.general.string = message.text
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .accessibilityLabel("نسخ الرسالة")
            ShareLink(item: message.text) {
                Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("مشاركة الرسالة")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    private func recordRow(_ record: ExternalRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.title).bold().foregroundStyle(.black)
            if !record.snippet.isEmpty {
                Text(String(record.snippet.prefix(420)))
                    .font(.callout).foregroundStyle(.black)
            }
            Text("\(record.sourceLabel) — \(record.fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(.secondary)
            if let url = record.url {
                HStack(spacing: 14) {
                    if let videoID = SheikhYouTube.videoID(
                        from: record.urlString) {
                        Button("شغّل هنا") {
                            model.playingVideoID = videoID
                            model.playingVideoTitle = record.title
                        }
                    }
                    Button("اعرض في شاشة الويب") {
                        model.external.openBrowser(url)
                        Task { await model.perform(.openWeb) }
                    }
                    Link("افتح المصدر", destination: url)
                }
                .font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(white: 0.97),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .stroke(Color.black.opacity(0.06), lineWidth: 1))
    }

    private func passageButton(_ passage: DisplayPassage) -> some View {
        Button {
            Task { await model.perform(.openPassage(passage)) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(passage.bookTitle) — \(passage.locator)")
                    .font(.caption.bold()).foregroundStyle(.secondary)
                if passage.bookID == "quran-tanzil" {
                    Text("Tanzil العثماني 1.1 — tanzil.net — CC BY 3.0")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if passage.provisional {
                    Text("نص رقمي مؤقت غير مدقق").font(.caption2).foregroundStyle(.orange)
                }
                // اقتباس قصير حرفي في المحادثة دائماً، والنص
                // الكامل خلف فتح المقطع.
                Text(SheikhDirectAnswer.excerpted(
                    passage, subjectForms: [],
                    verdictPhrase: nil).text)
                    .font(.body)
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
            .overlay(alignment: .top) {
                Divider().opacity(0.5)
            }
        }
        .buttonStyle(.plain)
    }
}

/// حقل كتابة بكيبورد CivilBoard المكتمل كما هو (Keyboard.swift).
/// في المحادثة حقل «مراسلة» بيضاوي واحد فيه + وميكروفون كالصورة
/// المطلوبة، والمكتبة والإعدادات والويب وإضافة PDF داخل +،
/// والكيبورد كامل العرض يظهر فقط عند لمس الحقل فلا كيبورد ظاهر
/// عند الفتح ولا لوحة نظام أبداً. الحقل عرض قابل للمس فقط، ليس
/// TextField. كيبورد واحد في التطبيق كله عبر activeKeyboardID.
struct SheikhTextField: View {
    @ObservedObject var model: AppModel
    let placeholder: String
    @Binding var text: String
    var vertical = false
    var pill = false
    var showsReligiousStrip = true
    var onSearchBooks: (() -> Void)? = nil
    var onSubmit: (() -> Void)? = nil
    var sendDisabled = false

    private var keyboardShown: Bool { model.activeKeyboardID == placeholder }

    private var dictationEnabled: Bool {
        !model.voice.isLiveCall && model.voice.state == .idle && !model.voice.isSpeaking
    }

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sendDisabled
    }

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            if pill {
                pillComposer
            } else {
                plainComposer
            }
            if keyboardShown {
                if showsReligiousStrip && !pill {
                    religiousStrip.padding(.horizontal, 12)
                }
                GlobalKeyboardView(text: $text, title: placeholder, usesBindingOnly: true,
                                   showsFormatBar: false, dictationEnabled: dictationEnabled,
                                   onSubmit: onSubmit) {
                    model.activeKeyboardID = nil
                }
                .frame(maxWidth: .infinity)
                .layoutPriority(2)
            }
        }
    }

    /// حقل المراسلة البيضاوي: + يميناً، «مراسلة» في الوسط،
    /// ميكروفون يساراً يصير زر إرسال عند الكتابة.
    private var pillComposer: some View {
        HStack(spacing: 10) {
            Menu {
                Button {
                    Task { await model.perform(.openLibrary) }
                } label: { Label("المكتبة", systemImage: "books.vertical") }
                Button {
                    Task { await model.perform(.openSettings) }
                } label: { Label("الإعدادات", systemImage: "gearshape") }
                Button {
                    Task { await model.perform(.openWeb) }
                } label: { Label("الويب للوقائع", systemImage: "globe") }
                Button {
                    Task { await model.perform(.requestVideoPhotos) }
                } label: { Label("فيديو من الصور — يشاهده شيخ ويفهمه", systemImage: "video.badge.plus") }
                Button {
                    Task { await model.perform(.requestVideoFiles) }
                } label: { Label("فيديو من الملفات — يشاهده شيخ ويفهمه", systemImage: "film") }
                Button {
                    Task { await model.perform(.requestImport(.trusted)) }
                } label: { Label("إضافة كتاب معتمد PDF", systemImage: "doc.badge.plus") }
                Button {
                    Task { await model.perform(.requestImport(.hostile)) }
                } label: { Label("إرفاق كتاب معادٍ PDF", systemImage: "exclamationmark.shield") }
            } label: {
                Image(systemName: "plus")
                    .font(.title3)
                    .foregroundStyle(.black)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("المكتبة والإعدادات والإضافة")

            Button { openKeyboard() } label: {
                Text(text.isEmpty ? placeholder
                     : text + (keyboardShown ? " ▏" : ""))
                    .font(.body)
                    .foregroundStyle(text.isEmpty ? Color.secondary : Color.black)
                    .multilineTextAlignment(.leading)
                    .lineLimit(vertical ? 4 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(placeholder)

            if canSend, let onSubmit {
                Button { onSubmit() } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.bold())
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("أرسل")
            } else {
                Button { startDictation() } label: {
                    Image(systemName: "mic")
                        .font(.title3)
                        .foregroundStyle(dictationEnabled ? Color.black : Color.gray)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .disabled(!dictationEnabled)
                .accessibilityLabel("إملاء صوتي")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.white, in: Capsule())
        .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.08), radius: 12, y: 3)
        .frame(maxWidth: 1100)
        .padding(.horizontal, 16)
    }

    private var plainComposer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if let onSubmit {
                Button { onSubmit() } label: {
                    Image(systemName: "arrow.up")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(canSend ? Color.black : Color.gray.opacity(0.45),
                                    in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("أرسل")
            }
            Button { openKeyboard() } label: {
                HStack(alignment: .bottom, spacing: 6) {
                    Text(text.isEmpty ? placeholder
                         : text + (keyboardShown ? " ▏" : ""))
                        .font(.body)
                        .foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(vertical ? 4 : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: keyboardShown
                          ? "keyboard.chevron.compact.down" : "keyboard")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 48)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 24))
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(keyboardShown ? Color.black.opacity(0.35)
                                : Color.gray.opacity(0.35), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 24))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(placeholder)
        }
        .padding(.horizontal, 12)
    }

    private func openKeyboard() {
        if keyboardShown {
            model.activeKeyboardID = nil
            return
        }
        // إنهاء أي تركيز/تحرير جارٍ حتى لا تظهر لوحة نظام مع كيبورد شيخ.
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        model.activeKeyboardID = placeholder
    }

    /// الميكروفون في حقل المراسلة: يفتح الكيبورد ثم يبدأ إملاء
    /// آبل داخل الجهاز في الحقل نفسه، فيراجع المستخدم ويرسل.
    private func startDictation() {
        if !keyboardShown { openKeyboard() }
        let field = placeholder
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(
                name: .alBayanToggleDictation, object: field)
        }
    }

    private var religiousStrip: some View {
        HStack(spacing: 8) {
            Button {
                NotificationCenter.default.post(name: .alBayanToggleDictation, object: placeholder)
            } label: {
                Label(dictationEnabled ? "إملاء صوتي" : "الإملاء متوقف أثناء المكالمة",
                      systemImage: "mic.fill")
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.bordered)
            .disabled(!dictationEnabled)
            ForEach(["﴿", "﴾", "ﷺ", "رضي الله عنه"], id: \.self) { symbol in
                Button(symbol) {
                    text += symbol == "رضي الله عنه" ? " رضي الله عنه " : symbol
                }
                .buttonStyle(.bordered)
            }
            if let onSearchBooks {
                Button { onSearchBooks() } label: {
                    Label("ابحث في الكتب", systemImage: "books.vertical")
                }
                .buttonStyle(.bordered)
                .disabled(!canSend)
            }
            Spacer(minLength: 0)
        }
    }
}
