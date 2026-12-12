import SwiftUI
import UniformTypeIdentifiers

public struct AlBayanView: View {
    @StateObject private var model = AppModel()

    public init() {}

    public var body: some View {
        NavigationStack(path: $model.path) {
            HomeView(model: model)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .library: LibraryView(model: model)
                    case .conversation: ConversationView(model: model)
                    case .web: ExternalWebView(model: model)
                    case .catalogBook(let id): CatalogBookView(model: model, bookID: id)
                    case .legacyBook(let id): LegacyBookView(model: model, bookID: id)
                    case .passage(let passage): PassageView(model: model, passage: passage)
                    }
                }
        }
        .safeAreaInset(edge: .bottom) { CommandBar(model: model) }
        .environment(\.layoutDirection, .rightToLeft)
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

/// شريط أمر حاضر في كل شاشة، ليعرف «هذه الصفحة» من سجل الحالة.
private struct CommandBar: View {
    @ObservedObject var model: AppModel
    @State private var command = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SheikhActivityView(model: model)
            SheikhTextField(model: model, placeholder: "أمر: افتح البخاري، احذف هذه الصفحة…",
                            text: $command, onSearchBooks: execute)
            HStack {
            Button("نفّذ") { execute() }
            .disabled(command.trimmingCharacters(in: .whitespaces).isEmpty)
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
        .font(.caption)
        .padding(8)
        .background(.bar)
    }

    private func execute() {
        let text = command; command = ""
        Task { await model.handle(text) }
    }
}

private struct HomeView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        List {
            Section("شيخ") {
                Text("عقل خاص في الكود: محلل عربي وTF-IDF وحالة تطبيق وأفعال منظمة، بلا نموذج خارجي أو أوزان. فهمه الحر أضيق من نموذج لغوي؛ قوته الكتب والتحقق والتحكم، وليس نموذج فتوى.")
                Button("المحادثة والصوت") { Task { await model.perform(.openConversation) } }
                Button("المكتبة") { Task { await model.perform(.openLibrary) } }
                Button("الويب للوقائع والأشخاص") { Task { await model.perform(.openWeb) } }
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
                Text(Catalog.quranBlocker).font(.caption)
                Text("المكالمة الحية بلا لمس بعد بدئها: استماع، فبحث في الكتب، فنطق، فعودة للاستماع. الميكروفون مغلق أثناء كلام الجهاز حتى لا يقاطع نفسه، فالمقاطعة حينها بزر.")
                    .font(.caption)
                Text("الويب معزول للوقائع والأشخاص والقوانين بمصادر وروابط وتاريخ، لا يدخل المكتبة ولا يُقتبس دليلاً؛ الدين والحلال والحرام من كتبك وحدها.")
                    .font(.caption)
                Text("التحكم داخل التطبيق فقط بأفعال معلنة، لا بنظام iPad.")
                    .font(.caption)
            }
            if let message = model.store.message { Section { Text(message) } }
        }
        .navigationTitle("شيخ")
    }

    private func state(_ book: CatalogBook) -> String {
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
            Section("الكتب المختارة — نصوص رقمية مؤقتة غير مدققة") {
                ForEach(Catalog.books) { book in
                    VStack(alignment: .leading, spacing: 6) {
                        Button(book.title) { Task { await model.perform(.openCatalogBook(book.id)) } }
                        Text(book.isBlocked ? book.author : "\(book.author) — OpenITI، CC BY-NC-SA 4.0، ليست الطبعة المطبوعة المرشحة.")
                            .font(.caption).foregroundStyle(.secondary)
                        if let reason = book.blockedReason {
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
                    if !book.isBlocked {
                        Text("نص رقمي مؤقت غير مدقق من OpenITI، CC BY-NC-SA 4.0. ليس الطبعة المطبوعة المرشحة، وصفحاته صفحات المصدر الرقمي.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if let reason = book.blockedReason {
                        Text(reason).foregroundStyle(.red)
                    } else if model.store.installed[book.id] == nil {
                        if model.store.busy.contains(book.id) { ProgressView() }
                        Text(model.store.status[book.id] ?? "غير منزّل بعد.").font(.caption)
                        Button("نزّل وفهرس الآن") { Task { await model.store.install(book) } }
                            .disabled(model.store.busy.contains(book.id))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            SheikhTextField(model: model, placeholder: "صفحة رقمية",
                                            text: $pageText, showsReligiousStrip: false)
                            Button("افتح") {
                                Task {
                                    guard let page = Int(pageText),
                                          let chunk = await model.store.chunk(bookID: book.id, digitalPage: page)
                                    else { note = "لم أجد هذه العلامة في المصدر."; return }
                                    await model.perform(.openPassage(display(book, chunk)))
                                }
                            }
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
                if passage.provisional {
                    Text("نص رقمي مؤقت غير مدقق، ليس الطبعة المطبوعة المرشحة. OpenITI، CC BY-NC-SA 4.0.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if passage.category == .hostile {
                    Text("من خانة الكتب المعادية: لا يُعتمد دليلاً، للفحص والرد من المعتمدة فقط.")
                        .font(.headline).foregroundStyle(.red)
                }
                Text(passage.text).textSelection(.enabled)
                HStack {
                    Button("استمع") { model.voice.speak(passage.text) }
                    Button("أوقف الصوت") { model.voice.stopSpeaking() }
                    Button("رجوع") { Task { await model.perform(.back) } }
                    Button("احذف هذه الصفحة من نسختي", role: .destructive) {
                        model.pendingPassageHide = passage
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
        VStack {
            List(model.messages) { message in
                VStack(alignment: .leading, spacing: 8) {
                    Text(message.isUser ? "أنت يا شيخ" : "شيخ — عقل خاص استخراجي")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                    Text(message.text)
                    ForEach(message.passages) { passage in
                        passageButton(passage)
                    }
                    if !message.externalRecords.isEmpty {
                        Text("مصادر خارجية — وقائع فقط، ليست دليلاً دينياً:")
                            .font(.headline).foregroundStyle(.blue)
                        ForEach(message.externalRecords) { record in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.title).bold()
                                if !record.snippet.isEmpty { Text(record.snippet).font(.caption) }
                                Text("\(record.sourceLabel) — \(record.fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2).foregroundStyle(.secondary)
                                if let url = record.url {
                                    HStack {
                                        Button("اعرض في شاشة الويب") {
                                            model.external.openBrowser(url)
                                            Task { await model.perform(.openWeb) }
                                        }
                                        Link("افتح المصدر", destination: url)
                                    }
                                    .font(.caption)
                                }
                            }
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
            }
            SheikhActivityView(model: model)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
            if model.voice.isListening, !model.voice.transcript.isEmpty {
                Text(model.voice.transcript).font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
            }
            if let error = model.voice.errorMessage {
                Text(error).font(.caption).foregroundStyle(.red).padding(.horizontal)
            }
            VStack(alignment: .leading, spacing: 6) {
                SheikhTextField(model: model, placeholder: "سؤال من كتبك أو أمر داخل التطبيق",
                                text: $input, vertical: true, onSearchBooks: send)
                HStack {
                    Spacer()
                    Button("أرسل") { send() }
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || model.isAnswering)
                }
            }
            .padding(.horizontal)
            HStack {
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
            }
            .buttonStyle(.borderedProminent)
            .padding()
            Text("بعد بدء المكالمة لا تحتاج لمساً: تكلّم واسكت نحو ثانية، فيبحث وينطق ثم يستمع مجدداً. البحث في كتب ضخمة قد يؤخر الجواب، والمقاطعة أثناء كلام الجهاز بزر. قد يخطئ التعرف والنطق في الأسماء والأسانيد.")
                .font(.caption2).foregroundStyle(.secondary).padding(.bottom, 8)
        }
        .navigationTitle("المحادثة")
    }

    private func send() {
        let text = input; input = ""
        Task { await model.handle(text) }
    }

    private func passageButton(_ passage: DisplayPassage) -> some View {
        Button {
            Task { await model.perform(.openPassage(passage)) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(passage.bookTitle) — \(passage.locator)")
                    .font(.caption.bold()).foregroundStyle(.secondary)
                if passage.provisional {
                    Text("نص رقمي مؤقت غير مدقق").font(.caption2).foregroundStyle(.orange)
                }
                Text(passage.text).foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
    }
}


/// حقل كتابة بكيبورد CivilBoard المكتمل كما هو (Keyboard.swift)، حوله شريط
/// «البيان»: زر إملاء صوتي كبير ورموز دينية وبحث الكتب، دون إعادة ترتيب
/// مفاتيحه. الكتابة في النص المربوط فقط، وشريط التنسيق والجدول مخفيان لأن
/// مواضع الكتابة هنا نص عادي لا صفحة منسقة. الإملاء داخل الجهاز فقط،
/// ويتوقف أثناء المكالمة الحية أو استماع شيخ أو نطقه.
struct SheikhTextField: View {
    @ObservedObject var model: AppModel
    let placeholder: String
    @Binding var text: String
    var vertical = false
    var showsReligiousStrip = true
    var onSearchBooks: (() -> Void)? = nil

    @State private var keyboardShown = false
    @FocusState private var systemFocused: Bool

    private var dictationEnabled: Bool {
        !model.voice.isLiveCall && model.voice.state == .idle && !model.voice.isSpeaking
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if vertical {
                    TextField(placeholder, text: $text, axis: .vertical)
                        .lineLimit(1...3)
                        .textFieldStyle(.roundedBorder)
                        .focused($systemFocused)
                } else {
                    TextField(placeholder, text: $text)
                        .textFieldStyle(.roundedBorder)
                        .focused($systemFocused)
                }
                Button {
                    keyboardShown.toggle()
                    if keyboardShown { systemFocused = false }
                } label: {
                    Image(systemName: keyboardShown ? "keyboard.chevron.compact.down" : "keyboard")
                        .font(.title3)
                }
                .accessibilityLabel(keyboardShown ? "أخفِ كيبورد شيخ" : "أظهر كيبورد شيخ")
            }
            if keyboardShown {
                if showsReligiousStrip { religiousStrip }
                GlobalKeyboardView(text: $text, title: placeholder, usesBindingOnly: true,
                                   showsFormatBar: false, dictationEnabled: dictationEnabled) {
                    keyboardShown = false
                }
                Text("كيبورد CivilBoard كما هو: عربي وإنجليزي وإملاء داخل الجهاز. شريط التنسيق والجدول مخفيان هنا لأن هذا نص عادي لا صفحة منسقة، فلا أدّعي عملهما. الرموز تُدرج في آخر النص.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .onChange(of: systemFocused) { _, focused in
            if focused { keyboardShown = false }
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
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Spacer(minLength: 0)
        }
    }
}
