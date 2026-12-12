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

struct Book: Codable, Identifiable {
    var id = UUID()
    let title: String
    let passages: [Passage]
}

struct SearchResult: Identifiable {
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

    func importPDF(_ url: URL) {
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
        books.removeAll { $0.title == title }
        books.append(Book(title: title, passages: passages))
        books.sort { $0.title < $1.title }
        save()
        message = "أُضيف «\(title)» وفُهرس محلياً."
    }

    func remove(_ book: Book) {
        books.removeAll { $0.id == book.id }
        save()
    }

    func search(_ query: String) -> [SearchResult] {
        let tokens = Self.tokens(query)
        guard !tokens.isEmpty else { return [] }

        var results: [SearchResult] = []
        for book in books {
            for passage in book.passages {
                let haystack = Self.normalized(passage.text)
                let matched = tokens.filter { haystack.contains($0) }
                // Require a meaningful overlap; never fabricate a result.
                let required = min(tokens.count, max(1, (tokens.count + 1) / 2))
                guard matched.count >= required else { continue }
                results.append(SearchResult(bookTitle: book.title, passage: passage, score: matched.count))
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
    @State private var results: [SearchResult] = []
    @State private var searched = false
    @State private var importing = false

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section("اسأل مكتبتك") {
                    TextField("اكتب كلمات من السؤال أو النص", text: $query, axis: .vertical)
                        .lineLimit(1...4)
                    Button("ابحث في كتبي فقط") {
                        results = store.search(query)
                        searched = true
                    }
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if searched && results.isEmpty {
                        Text("لم أجده في مكتبتك.")
                            .font(.headline)
                    }
                }

                if !results.isEmpty {
                    Section("النصوص التي وجدتها") {
                        ForEach(results) { result in
                            VStack(alignment: .leading, spacing: 8) {
                                Text("\(result.bookTitle) — صفحة PDF \(result.passage.page)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                Text(result.passage.text)
                                    .textSelection(.enabled)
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

                Section("مكتبتي") {
                    if store.books.isEmpty {
                        Text("لم تُضف كتباً بعد.")
                    }
                    ForEach(store.books) { book in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(book.title)
                                Text("\(book.passages.count) مقطعاً مفهرساً")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("حذف", role: .destructive) { store.remove(book) }
                        }
                    }
                    Button("إضافة كتاب PDF") { importing = true }
                }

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
                    urls.forEach(store.importPDF)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
