import SwiftUI
import UIKit
import UniformTypeIdentifiers

public struct AlBayanView: View {
    @StateObject private var model = AppModel()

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
        .fileImporter(isPresented: $model.importing, allowedContentTypes: [.pdf],
                      allowsMultipleSelection: true) { outcome in
            if case .success(let urls) = outcome {
                Task { @MainActor in
                    for url in urls { await model.store.importPDF(url, category: model.importCategory) }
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
                    .fill(Color.accentColor)
                    .frame(width: 8, height: 8)
                    .scaleEffect(pulsing ? 1.5 : 0.7)
                    .opacity(pulsing ? 1 : 0.4)
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.12), in: Capsule())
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
            Section("شيخ") {
                Text("مسلم سني سلفي، دينه وعقيدته من القرآن وكتبك المضافة فقط لا الويب، يدافع عن التوحيد والسنة والصحابة رضي الله عنهم وأمهات المؤمنين والأنبياء عليهم السلام ورموز الدين، ولا يسبهم ولا يطعن فيهم ولا يكرر ألفاظ السب المعادية أبداً.")
                Text("عقل خاص في الكود: محلل عربي وTF-IDF وحالة تطبيق وأفعال منظمة، بلا نموذج خارجي أو أوزان. فهمه الحر أضيق من نموذج لغوي؛ قوته القرآن والكتب والتحقق والتحكم.")
                Button("المحادثة والصوت") { Task { await model.perform(.openConversation) } }
                Button("المكتبة") { Task { await model.perform(.openLibrary) } }
                Button("الويب للوقائع والأشخاص") { Task { await model.perform(.openWeb) } }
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
                Text("التنزيل صريح أول مرة من OpenITI، ثم العمل دون اتصال. كل نص مرشح موسوم: نص رقمي مؤقت غير مدقق، ليس الطبعة المطبوعة المرشحة. العزو: OpenITI، الترخيص CC BY-NC-SA 4.0.")
                    .font(.caption)
                Button("نزّل كل المتاح قانوناً") {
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
            return "مثبت محلياً: \(info.chunkCount) مقطعاً. نص رقمي مؤقت غير مدقق."
        }
        return "غير منزّل بعد."
    }
}

private struct LibraryView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        List {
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
                     ? SheikhGuard.sanitizeHostileDisplay(passage.text)
                     : passage.text)
                    .textSelection(.enabled)
                HStack {
                    Button("استمع") {
                        model.voice.speak(passage.category == .hostile
                            ? SheikhGuard.sanitizeHostileDisplay(passage.text)
                            : passage.text)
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

private struct ConversationView: View {
    @ObservedObject var model: AppModel
    @State private var input = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(model.messages) { message in
                            bubble(message)
                                .id(message.id)
                        }
                        SheikhActivityView(model: model)
                            .id("activity")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
            loadingBanner
            callPanel
            callButtons
            SheikhTextField(model: model, placeholder: "اسأل شيخ من كتبك أو أمره…",
                            text: $input, vertical: true, onSearchBooks: send,
                            onSubmit: send, sendDisabled: model.isAnswering)
                .padding(.top, 8)
                .padding(.bottom, 10)
        }
        .background(Color(white: 0.985))
        .environment(\.colorScheme, .light)
        .navigationTitle("شيخ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarLeading) {
                Button {
                    Task { await model.perform(.openLibrary) }
                } label: {
                    Label("المكتبة", systemImage: "books.vertical")
                }
                Button {
                    Task { await model.perform(.openWeb) }
                } label: {
                    Label("الويب", systemImage: "globe")
                }
                Button {
                    Task { await model.perform(.openSettings) }
                } label: {
                    Label("الإعدادات", systemImage: "gearshape")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if model.voice.isLiveCall {
                    Button(role: .destructive) {
                        model.voice.endLiveCall()
                    } label: {
                        Label("أنهِ الاتصال", systemImage: "phone.down.fill")
                    }
                } else {
                    Button {
                        model.voice.startLiveCall()
                    } label: {
                        Label("اتصال", systemImage: "phone.fill")
                    }
                    .disabled(model.voice.state == .thinking || model.voice.isListening)
                }
            }
        }
    }

    /// حالة تحميل القرآن والكتب شريط صغير فوق المرسِل: لا يحجب
    /// المحادثة ولا الكيبورد ولا الصوت، والفشل بخطأ وزر إعادة.
    @ViewBuilder
    private var loadingBanner: some View {
        let busyBooks = Catalog.books.filter {
            model.store.busy.contains($0.id)
        }
        if !model.quran.isReady || !busyBooks.isEmpty {
            HStack(spacing: 8) {
                if case .downloading = model.quran.state {
                    ProgressView()
                }
                VStack(alignment: .leading, spacing: 2) {
                    if !model.quran.isReady {
                        Text(model.quran.statusText)
                    }
                    ForEach(busyBooks) { book in
                        Text(model.store.status[book.id]
                             ?? "ينزّل \(book.title)…")
                    }
                }
                .font(.caption)
                Spacer(minLength: 0)
                if case .failed = model.quran.state {
                    Button("أعد تنزيل القرآن") {
                        Task { await model.quran.retry() }
                    }
                    .font(.caption.bold())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(white: 0.94),
                        in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 12)
            .padding(.top, 6)
        }
    }

    /// حالة المكالمة ونص كلام شيخ وكلام المستخدم وخطأ الصوت، كلها ظاهرة
    /// في مكان المكالمة فلا صمت غامض.
    @ViewBuilder
    private var callPanel: some View {
        if model.voice.isLiveCall || model.voice.isListening
            || model.voice.isSpeaking || model.voice.errorMessage != nil {
            VStack(alignment: .leading, spacing: 4) {
                if model.voice.isLiveCall || model.voice.isListening
                    || model.voice.isSpeaking {
                    HStack(spacing: 8) {
                        Image(systemName: model.voice.isListening ? "ear"
                              : model.voice.isSpeaking ? "speaker.wave.2" : "phone")
                        Text(model.voice.statusText).bold()
                    }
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(white: 0.94),
                        in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 12)
            .padding(.top, 6)
        }
    }

    private var callButtons: some View {
        HStack(spacing: 10) {
            if model.voice.isLiveCall {
                Button("أنهِ المكالمة", role: .destructive) { model.voice.endLiveCall() }
            } else {
                Button("ابدأ المكالمة الحية") { model.voice.startLiveCall() }
                    .disabled(model.voice.state == .thinking || model.voice.isListening)
                Button(model.voice.isListening ? "أنهِ الكلام" : "تكلّم مرة") {
                    if model.voice.isListening { model.voice.stopListening() }
                    else { model.voice.startListening() }
                }
            }
            Button("قاطع النطق") { model.voice.stopSpeaking() }
                .disabled(!model.voice.isSpeaking)
            Spacer(minLength: 0)
        }
        .buttonStyle(.borderedProminent)
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !model.isAnswering else { return }
        input = ""
        Task { await model.handle(text) }
    }

    private func bubble(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if message.isUser { Spacer(minLength: 60) }
            VStack(alignment: .leading, spacing: 8) {
                Text(message.text)
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                ForEach(message.passages) { passage in
                    passageButton(passage)
                }
                if !message.externalRecords.isEmpty {
                    Text("مصادر خارجية — وقائع فقط، ليست دليلاً دينياً:")
                        .font(.headline).foregroundStyle(.blue)
                    ForEach(message.externalRecords) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.title).bold().foregroundStyle(.black)
                            if !record.snippet.isEmpty {
                                Text(record.snippet).font(.callout).foregroundStyle(.black)
                            }
                            Text("\(record.sourceLabel) — \(record.fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                            if let url = record.url {
                                HStack {
                                    if let videoID = SheikhYouTube.videoID(
                                        from: record.urlString) {
                                        Button("شغّل بالمشغل الرسمي هنا") {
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
                        .padding(10)
                        .background(Color.white.opacity(0.75),
                                    in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                if !message.hostilePassages.isEmpty {
                    Text("تحذير: وُجدت نصوص في الخانة المعادية، لا تُعتمد دليلاً.")
                        .font(.headline).foregroundStyle(.red)
                    ForEach(message.hostilePassages) { passage in
                        passageButton(passage)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(message.isUser
                        ? Color(red: 0.78, green: 0.87, blue: 0.98)
                        : Color(white: 0.93),
                        in: RoundedRectangle(cornerRadius: 22))
            .frame(maxWidth: 720, alignment: message.isUser ? .trailing : .leading)
            if !message.isUser { Spacer(minLength: 60) }
        }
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
                Text(passage.text).foregroundStyle(.black)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color.white.opacity(0.75),
                        in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// حقل كتابة بكيبورد CivilBoard المكتمل كما هو (Keyboard.swift)، حوله شريط
/// «البيان»: زر إملاء صوتي كبير ورموز دينية وبحث الكتب، دون إعادة ترتيب
/// مفاتيحه. الحقل عرض قابل للمس فقط، ليس TextField، فلا تستدعي لوحة نظام
/// iPad أبداً؛ كيبورد واحد فقط في التطبيق كله عبر activeKeyboardID، وفتحه
/// ينهي أي تحرير جارٍ. Enter وزر الإرسال الكبير بجانب الحقل يرسلان النص
/// غير الفارغ في مواضع الإرسال. شريط التنسيق والجدول مخفيان لأن مواضع
/// الكتابة هنا نص عادي لا صفحة منسقة، فلا يُدّعى عملهما. الإملاء داخل
/// الجهاز فقط، ويتوقف أثناء المكالمة الحية أو استماع شيخ أو نطقه.
struct SheikhTextField: View {
    @ObservedObject var model: AppModel
    let placeholder: String
    @Binding var text: String
    var vertical = false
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
            HStack(alignment: .bottom, spacing: 8) {
                if let onSubmit {
                    Button { onSubmit() } label: {
                        Image(systemName: "arrow.up")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(canSend ? Color.blue : Color.gray.opacity(0.45),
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
                            .stroke(keyboardShown ? Color.blue.opacity(0.6)
                                    : Color.gray.opacity(0.35), lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 24))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(placeholder)
            }
            .padding(.horizontal, 12)
            if keyboardShown {
                if showsReligiousStrip { religiousStrip.padding(.horizontal, 12) }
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
            .buttonStyle(.borderedProminent)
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
