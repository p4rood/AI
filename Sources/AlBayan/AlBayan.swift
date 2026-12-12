import AVFoundation
import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct Passage: Codable, Identifiable {
    var id = UUID()
    let page: Int
    let text: String
}

enum BookCategory: String, Codable {
    case trusted
    case hostile
}

struct Book: Codable, Identifiable {
    var id = UUID()
    let title: String
    let passages: [Passage]
    // Optional so libraries saved by 0.1.1 still decode.
    var category: BookCategory? = .trusted
    var effectiveCategory: BookCategory { category ?? .trusted }
}

struct SearchResult: Identifiable {
    let category: BookCategory
    let bookTitle: String
    let passage: Passage
    let score: Int
    var id: UUID { passage.id }
}

final class LibraryStore: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published var message: String?

    private let synthesizer = AVSpeechSynthesizer()

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("albayan-library.json")
    }

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Book].self, from: data) {
            books = saved
        }
    }

    func importPDF(_ url: URL, category: BookCategory) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let document = PDFDocument(url: url) else {
            message = "تعذّرت قراءة ملف PDF."
            return
        }

        var passages: [Passage] = []
        for index in 0..<document.pageCount {
            guard let raw = document.page(at: index)?.string else { continue }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            for chunk in Self.chunks(text) {
                passages.append(Passage(page: index + 1, text: chunk))
            }
        }

        guard !passages.isEmpty else {
            message = "لا يوجد نص قابل للاستخراج في هذا الملف. قد يكون مصوراً ويحتاج OCR."
            return
        }

        let title = url.deletingPathExtension().lastPathComponent
        books.removeAll { $0.title == title && $0.effectiveCategory == category }
        books.append(Book(title: title, passages: passages, category: category))
        books.sort { $0.title < $1.title }
        save()
        message = "أُضيف «\(title)» وفُهرس محلياً."
    }

    func remove(_ book: Book) {
        books.removeAll { $0.id == book.id }
        save()
    }

    func search(_ query: String, category: BookCategory) -> [SearchResult] {
        let tokens = Self.tokens(query)
        guard !tokens.isEmpty else { return [] }

        var results: [SearchResult] = []
        for book in books where book.effectiveCategory == category {
            for passage in book.passages {
                let haystack = Self.normalized(passage.text)
                let matched = tokens.filter { haystack.contains($0) }
                // Require a meaningful overlap; never fabricate a result.
                let required = min(tokens.count, max(1, (tokens.count + 1) / 2))
                guard matched.count >= required else { continue }
                results.append(SearchResult(category: category, bookTitle: book.title, passage: passage, score: matched.count))
            }
        }
        return Array(results.sorted { $0.score > $1.score }.prefix(12))
    }

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("ar") }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "ar-SA")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(books)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            message = "تعذّر حفظ المكتبة محلياً."
        }
    }

    private static func chunks(_ text: String, size: Int = 1000) -> [String] {
        var result: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            result.append(String(text[start..<end]))
            start = end
        }
        return result
    }

    private static func normalized(_ text: String) -> String {
        var value = text.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "ar")
        )
        for (from, to) in [("إ", "ا"), ("أ", "ا"), ("آ", "ا"), ("ى", "ي"), ("ة", "ه"), ("ـ", "")] {
            value = value.replacingOccurrences(of: from, with: to)
        }
        return value
    }

    private static func tokens(_ text: String) -> [String] {
        Array(Set(normalized(text)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 }))
    }
}

public struct AlBayanView: View {
    @StateObject private var store = LibraryStore()
    @State private var query = ""
    @State private var trustedResults: [SearchResult] = []
    @State private var hostileResults: [SearchResult] = []
    @State private var searched = false
    @State private var importing = false
    @State private var importCategory = BookCategory.trusted

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section("اسأل مكتبتك") {
                    TextField("اكتب كلمات من السؤال أو النص", text: $query, axis: .vertical)
                        .lineLimit(1...4)
                    Text("شيخك لا يبحث في الويب ولا يوتيوب؛ ينظر في مكتبته فقط.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("ابحث في كتبي فقط") {
                        trustedResults = store.search(query, category: .trusted)
                        hostileResults = store.search(query, category: .hostile)
                        searched = true
                    }
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if searched && trustedResults.isEmpty {
                        Text("لم أجده في مكتبتك.")
                            .font(.headline)
                    }
                }

                if !trustedResults.isEmpty {
                    resultsSection("الدليل من المكتبة المعتمدة", results: trustedResults, warning: nil)
                }
                if !hostileResults.isEmpty {
                    resultsSection(
                        "تحذير: نصوص من خانة الكتب المعادية",
                        results: hostileResults,
                        warning: "هذه النصوص لا تُعتمد دليلاً. تُعرض كما هي للفحص والرد عليها من المكتبة المعتمدة فقط."
                    )
                }

                librarySection("المكتبة المعتمدة", category: .trusted, button: "إضافة كتاب معتمد PDF")
                librarySection("خانة الكتب المعادية", category: .hostile, button: "إرفاق كتاب معادٍ PDF")

                if let message = store.message {
                    Section { Text(message) }
                }
            }
            .navigationTitle("البيان")
            .fileImporter(
                isPresented: $importing,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: true
            ) { outcome in
                if case .success(let urls) = outcome {
                    urls.forEach { store.importPDF($0, category: importCategory) }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder
    private func resultsSection(_ title: String, results: [SearchResult], warning: String?) -> some View {
        Section(title) {
            if let warning {
                Text(warning).font(.headline).foregroundStyle(.red)
            }
            ForEach(results) { result in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(result.bookTitle) — صفحة PDF \(result.passage.page)")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(result.passage.text).textSelection(.enabled)
                    HStack {
                        Button("استمع") { store.speak(result.passage.text) }
                        Button("أوقف الصوت") { store.stopSpeaking() }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder
    private func librarySection(_ title: String, category: BookCategory, button: String) -> some View {
        Section(title) {
            let books = store.books.filter { $0.effectiveCategory == category }
            if books.isEmpty { Text("لا كتب هنا بعد.") }
            ForEach(books) { book in
                HStack {
                    VStack(alignment: .leading) {
                        Text(book.title)
                        Text("\(book.passages.count) مقطعاً مفهرساً")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("حذف", role: .destructive) { store.remove(book) }
                }
            }
            Button(button) {
                importCategory = category
                importing = true
            }
        }
    }
}
