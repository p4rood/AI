import AVFoundation
import CoreTransferable
import Foundation
import SoundAnalysis
import Speech
import UniformTypeIdentifiers
import Vision

// MARK: - فهم مقطع محلي على الجهاز وحده
//
// الفيديو الذي يرفعه المستخدم من صوره أو ملفاته يُحلل داخل
// التطبيق فقط: إطارات عند تغير المشهد وبفواصل، قراءة النص
// الظاهر وتصنيف المشهد والأشياء وعدد الأشخاص الظاهرين بلا
// هوية بأدوات Vision، تفريغ كلام عربي على الجهاز بتوقيتات
// بـSpeech، وتصنيف أصوات بـSoundAnalysis، ثم دمج الكل في خط
// زمني واحد. لا نموذج رؤية خارجي، ولا تعرف على وجه ولا قالب
// وجه ولا «أقرب شكل»، ولا ادعاء فهم بشري لكل شيء؛ أخطاء
// التفريغ والقراءة وثقتها تظهر للمستخدم. هوية المتكلم من اسمه
// في الكلام أو الكتابة الظاهرة أو بيانات المقطع أو كلام
// المستخدم، أو بحث عبارات دقيقة من كلامه في الويب، وإلا
// «لم يثبت». الدين والحكم من القرآن وكتب المستخدم وحدها؛
// الويب للهوية والسيرة والوقائع بمصادر وتواريخ في ذاكرة
// خارجية معزولة لا تدخل الفهرس الديني ولا الأوزان الدينية.

/// ملف فيديو من الصور عبر PhotosPicker، يُنسخ لملف مؤقت
/// ويُحذف بعد التحليل، فلا يبقى في التطبيق.
struct SheikhVideoFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "sheikh-video-\(UUID().uuidString).\(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return SheikhVideoFile(url: copy)
        }
    }
}

struct SheikhVideoEvent: Codable, Identifiable {
    var id = UUID()
    let time: Double
    let kind: String
    let text: String
    let confidence: Double?
    var stamp: String { SheikhVideo.stamp(time) }
}

struct SheikhVideoClaim: Codable, Identifiable {
    var id = UUID()
    let time: Double?
    let text: String
    let religious: Bool
}

struct SheikhVideoContext: Codable {
    var title: String
    var source: String
    var duration: Double?
    var speaker: String?
    var speakerEvidence: String?
    var transcript: String
    var events: [SheikhVideoEvent]
    var claims: [SheikhVideoClaim]
    var method: String
    var limits: [String]
    var exactPhrase: String?
    var createdAt = Date()
}

struct SheikhVideoAnalysis {
    var context: SheikhVideoContext
    var identityCandidates: [(name: String, evidence: String)]
}

enum SheikhVideoError: LocalizedError {
    case tooLarge(String)
    case noVideoTrack
    case speechUnavailable(String)
    var errorDescription: String? {
        switch self {
        case .tooLarge(let why): return why
        case .noVideoTrack: return "لا مسار فيديو قابل للقراءة في هذا الملف."
        case .speechUnavailable(let why): return why
        }
    }
}

enum SheikhVideo {
    static let maxBytes: Int64 = 2_000_000_000
    static let maxAnalyzedSeconds: Double = 3 * 3600
    static let maxSampledFrames = 72
    static let maxKeptFrames = 24

    static func stamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }

    // MARK: تحليل محلي كامل بمراحل وتقدم وإلغاء وسقوف ذاكرة

    static func analyze(
        url: URL,
        progress: @escaping @MainActor (Double, String) -> Void
    ) async throws -> SheikhVideoAnalysis {
        let size = (try? FileManager.default.attributesOfItem(
            atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size <= maxBytes else {
            throw SheikhVideoError.tooLarge(
                "الملف أكبر من سقف التحليل على الجهاز (2GB)؛ قصّ المقطع أو اختر نسخة أصغر.")
        }
        let asset = AVURLAsset(url: url)
        await progress(0.03, "أقرأ بيانات المقطع ومدته…")
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else {
            throw SheikhVideoError.noVideoTrack
        }
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else { throw SheikhVideoError.noVideoTrack }
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let analyzed = min(duration, maxAnalyzedSeconds)
        var limits: [String] = []
        if duration > analyzed {
            limits.append("حللت أول \(stamp(analyzed)) من \(stamp(duration)) بسقف الذاكرة والوقت، لا المقطع كله.")
        }
        var metaTitle = url.deletingPathExtension().lastPathComponent
        var metaArtist: String?
        if let metadata = try? await asset.load(.commonMetadata) {
            for item in metadata {
                guard let value = item.stringValue,
                      !value.trimmingCharacters(in: .whitespaces).isEmpty
                else { continue }
                if item.identifier == .commonIdentifierTitle { metaTitle = value }
                if item.identifier == .commonIdentifierArtist { metaArtist = value }
                if item.identifier == .commonIdentifierCreator, metaArtist == nil {
                    metaArtist = value
                }
            }
        }

        // إطارات: عينات بفواصل، ويُحتفظ بإطار عند تغير المشهد
        // أو كل 15 ثانية على الأقل، بسقف عدد وحجم صورة.
        await progress(0.08, "ألتقط إطارات عند تغير المشهد…")
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        let sampleCount = min(maxSampledFrames,
                              max(4, Int(analyzed / 5) + 1))
        var events: [SheikhVideoEvent] = []
        var ocrLines: [String] = []
        var lastPrint: [Double]?
        var lastKept = -100.0
        var kept = 0
        for index in 0..<sampleCount {
            try Task.checkCancellation()
            let time = analyzed * Double(index) / Double(max(1, sampleCount - 1))
            await progress(0.08 + 0.34 * Double(index) / Double(sampleCount),
                           "أفحص الإطارات والمشاهد \(index + 1)/\(sampleCount)…")
            guard let image = try? await generator.image(
                at: CMTime(seconds: time, preferredTimescale: 600)).image
            else { continue }
            let print = fingerprint(image)
            let changed = lastPrint.map { distance($0, print) > 0.16 } ?? true
            guard changed || time - lastKept >= 15, kept < maxKeptFrames
            else { continue }
            lastPrint = print
            lastKept = time
            kept += 1
            let frame = inspect(image)
            if !frame.text.isEmpty {
                ocrLines.append(contentsOf: frame.text)
                events.append(SheikhVideoEvent(
                    time: time, kind: "نص ظاهر",
                    text: frame.text.joined(separator: " / "),
                    confidence: frame.textConfidence))
            }
            if !frame.labels.isEmpty {
                events.append(SheikhVideoEvent(
                    time: time, kind: "مشهد",
                    text: frame.labels.joined(separator: "، "),
                    confidence: frame.labelConfidence))
            }
            if frame.people > 0 {
                events.append(SheikhVideoEvent(
                    time: time, kind: "أشخاص ظاهرون",
                    text: "\(frame.people) شخص ظاهر تقريباً، بلا هوية ولا تعرف على وجه",
                    confidence: nil))
            }
            if frame.rectangles > 0 {
                events.append(SheikhVideoEvent(
                    time: time, kind: "أشكال",
                    text: "\(frame.rectangles) شكل مستطيل ظاهر (شاشة أو لوحة أو إطار غالباً)",
                    confidence: nil))
            }
        }
        if kept == 0 {
            limits.append("لم أستطع استخراج إطارات قابلة للفحص؛ الصوت وحده إن وجد.")
        }

        // الصوت: قطع 10 دقائق تُصدَّر مؤقتاً، تفريغ عربي على
        // الجهاز بتوقيتات وتصنيف أصوات، ثم تُحذف القطع.
        var segments: [(time: Double, end: Double, text: String, confidence: Double)] = []
        if audioTracks.isEmpty {
            limits.append("لا مسار صوت في الملف، فلا كلام مفرغاً.")
        } else {
            let chunkSeconds = 600.0
            let chunks = Int(ceil(analyzed / chunkSeconds))
            for chunk in 0..<chunks {
                try Task.checkCancellation()
                let start = Double(chunk) * chunkSeconds
                let length = min(chunkSeconds, analyzed - start)
                await progress(0.45 + 0.45 * Double(chunk) / Double(max(1, chunks)),
                               "أفرّغ الكلام عربياً على الجهاز وأصنّف الصوت \(chunk + 1)/\(chunks)…")
                guard let audioURL = try? await exportAudio(
                    asset: asset, start: start, length: length)
                else {
                    limits.append("تعذر استخراج صوت القطعة عند \(stamp(start)).")
                    continue
                }
                defer { try? FileManager.default.removeItem(at: audioURL) }
                do {
                    let heard = try await transcribe(audioURL: audioURL)
                    segments.append(contentsOf: heard.map {
                        (time: $0.time + start, end: $0.end + start,
                         text: $0.text, confidence: $0.confidence)
                    })
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    limits.append("تفريغ الصوت عند \(stamp(start)): \(error.localizedDescription)")
                }
                for sound in classifySounds(audioURL: audioURL) {
                    events.append(SheikhVideoEvent(
                        time: sound.time + start, kind: "صوت",
                        text: sound.label, confidence: sound.confidence))
                }
            }
        }
        await progress(0.94, "أدمج الصوت والصورة والنص في خط زمني واحد…")
        let utterances = groupUtterances(segments)
        for utterance in utterances {
            events.append(SheikhVideoEvent(
                time: utterance.time, kind: "كلام",
                text: utterance.text, confidence: utterance.confidence))
        }
        events.sort { $0.time < $1.time }
        let transcript = utterances.map { $0.text }.joined(separator: " ")
        if transcript.isEmpty, !audioTracks.isEmpty {
            limits.append("لم يخرج تفريغ كلام واضح؛ قد يكون الصوت ضعيفاً أو غير عربي أو بلا كلام، ولن أخترع كلاماً.")
        }
        let claims = extractClaims(utterances: utterances)
        let candidates = identityCandidates(
            title: metaTitle, artist: metaArtist,
            ocr: ocrLines, transcript: transcript)
        let context = SheikhVideoContext(
            title: metaTitle, source: "فيديو محلي من جهازك",
            duration: duration,
            speaker: candidates.first?.name,
            speakerEvidence: candidates.first?.evidence,
            transcript: String(transcript.prefix(60_000)),
            events: Array(events.prefix(400)),
            claims: claims,
            method: methodSummary(transcript),
            limits: limits,
            exactPhrase: exactPhrase(transcript))
        await progress(1, "اكتمل تحليل المقطع على الجهاز.")
        return SheikhVideoAnalysis(context: context,
                                   identityCandidates: candidates)
    }

    private static func fingerprint(_ image: CGImage) -> [Double] {
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side,
            bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return stride(from: 0, to: pixels.count, by: 4).map {
            (Double(pixels[$0]) + Double(pixels[$0 + 1])
                + Double(pixels[$0 + 2])) / 765
        }
    }

    private static func distance(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        return zip(a, b).map { abs($0 - $1) }.reduce(0, +) / Double(a.count)
    }

    private struct FrameFacts {
        var text: [String] = []
        var textConfidence: Double?
        var labels: [String] = []
        var labelConfidence: Double?
        var people = 0
        var rectangles = 0
    }

    /// Vision على الجهاز: نص ظاهر ومشهد وأشياء وحيوان وعدد
    /// أشخاص وأشكال. لا هوية ولا وجه ولا قالب.
    private static func inspect(_ image: CGImage) -> FrameFacts {
        var facts = FrameFacts()
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.recognitionLanguages = ["ar-SA", "en-US"]
        textRequest.usesLanguageCorrection = true
        let classify = VNClassifyImageRequest()
        let animals = VNRecognizeAnimalsRequest()
        let humans = VNDetectHumanRectanglesRequest()
        let rectangles = VNDetectRectanglesRequest()
        rectangles.maximumObservations = 8
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([textRequest, classify, animals, humans, rectangles])
        var confidences: [Double] = []
        for observation in textRequest.results ?? [] {
            guard let best = observation.topCandidates(1).first,
                  best.confidence > 0.35 else { continue }
            let line = best.string.trimmingCharacters(in: .whitespaces)
            if line.count >= 3, !facts.text.contains(line) {
                facts.text.append(String(line.prefix(160)))
                confidences.append(Double(best.confidence))
            }
        }
        facts.text = Array(facts.text.prefix(8))
        if !confidences.isEmpty {
            facts.textConfidence = confidences.reduce(0, +) / Double(confidences.count)
        }
        var labels: [String] = []
        var labelConf: [Double] = []
        for observation in (classify.results ?? [])
        where observation.confidence > 0.35 {
            labels.append(arabicLabel(observation.identifier))
            labelConf.append(Double(observation.confidence))
            if labels.count >= 5 { break }
        }
        for observation in animals.results ?? [] {
            if let best = observation.labels.first, best.confidence > 0.5 {
                labels.append(arabicLabel(best.identifier))
            }
        }
        facts.labels = Array(Set(labels)).sorted()
        if !labelConf.isEmpty {
            facts.labelConfidence = labelConf.reduce(0, +) / Double(labelConf.count)
        }
        facts.people = humans.results?.count ?? 0
        facts.rectangles = (rectangles.results ?? [])
            .filter { $0.confidence > 0.6 }.count
        return facts
    }

    private static func arabicLabel(_ identifier: String) -> String {
        let map = ["person": "شخص", "people": "أشخاص", "man": "رجل",
                   "woman": "امرأة", "child": "طفل", "indoor": "داخلي",
                   "outdoor": "خارجي", "building": "مبنى", "room": "غرفة",
                   "book": "كتاب", "paper": "ورق", "screen": "شاشة",
                   "television": "تلفاز", "computer": "حاسوب",
                   "phone": "هاتف", "car": "سيارة", "street": "شارع",
                   "mosque": "مسجد", "cat": "قط", "dog": "كلب",
                   "bird": "طائر", "horse": "حصان", "food": "طعام",
                   "table": "طاولة", "chair": "كرسي", "microphone": "ميكروفون"]
        return map[identifier.lowercased()] ?? identifier
    }

    private final class CancelBox<T> {
        var value: T?
    }

    private static func exportAudio(asset: AVAsset, start: Double,
                                    length: Double) async throws -> URL {
        guard let session = AVAssetExportSession(
            asset: asset, presetName: AVAssetExportPresetAppleM4A)
        else { throw SheikhVideoError.noVideoTrack }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("sheikh-audio-\(UUID().uuidString).m4a")
        session.outputURL = output
        session.outputFileType = .m4a
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: length, preferredTimescale: 600))
        let box = CancelBox<AVAssetExportSession>()
        box.value = session
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                session.exportAsynchronously {
                    if session.status == .completed {
                        continuation.resume(returning: output)
                    } else {
                        continuation.resume(throwing: session.error
                            ?? SheikhVideoError.noVideoTrack)
                    }
                }
            }
        } onCancel: {
            box.value?.cancelExport()
        }
    }

    /// تفريغ عربي على الجهاز فقط؛ إن لم يدعمه الجهاز قيل صراحة
    /// ولم يُرسل الصوت لخادم.
    private static func transcribe(audioURL: URL) async throws
        -> [(time: Double, end: Double, text: String, confidence: Double)] {
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization {
                continuation.resume(returning: $0)
            }
        }
        guard status == .authorized else {
            throw SheikhVideoError.speechUnavailable(
                "إذن التعرف على الكلام غير ممنوح، فلم أفرّغ الصوت.")
        }
        guard let recognizer = SFSpeechRecognizer(
            locale: Locale(identifier: "ar-SA")), recognizer.isAvailable
        else {
            throw SheikhVideoError.speechUnavailable(
                "التعرف العربي على الكلام غير متاح على هذا الجهاز الآن.")
        }
        guard recognizer.supportsOnDeviceRecognition else {
            throw SheikhVideoError.speechUnavailable(
                "جهازك لا يدعم التفريغ العربي على الجهاز، ولن أرسل صوت مقطعك لخادم.")
        }
        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.taskHint = .dictation
        let box = CancelBox<SFSpeechRecognitionTask>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                var resumed = false
                box.value = recognizer.recognitionTask(with: request) { result, error in
                    guard !resumed else { return }
                    if let error {
                        resumed = true
                        continuation.resume(throwing: error)
                        return
                    }
                    guard let result, result.isFinal else { return }
                    resumed = true
                    let segments = result.bestTranscription.segments.map {
                        (time: $0.timestamp, end: $0.timestamp + $0.duration,
                         text: $0.substring,
                         confidence: Double($0.confidence))
                    }
                    continuation.resume(returning: segments)
                }
            }
        } onCancel: {
            box.value?.cancel()
        }
    }

    private final class SoundObserver: NSObject, SNResultsObserving {
        var found: [(time: Double, label: String, confidence: Double)] = []
        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult,
                  let best = result.classifications.first,
                  best.confidence > 0.55 else { return }
            found.append((time: result.timeRange.start.seconds,
                          label: SheikhVideo.arabicSound(best.identifier),
                          confidence: best.confidence))
        }
        func request(_ request: SNRequest, didFailWithError error: Error) {}
        func requestDidComplete(_ request: SNRequest) {}
    }

    static func arabicSound(_ identifier: String) -> String {
        let map = ["speech": "كلام", "music": "موسيقى", "silence": "صمت",
                   "singing": "غناء", "applause": "تصفيق",
                   "laughter": "ضحك", "crying": "بكاء",
                   "shouting": "صراخ", "whispering": "همس",
                   "telephone": "هاتف", "alarm": "منبه",
                   "vehicle": "مركبة", "engine": "محرك",
                   "gunshot": "إطلاق نار محتمل", "explosion": "انفجار محتمل",
                   "rain": "مطر", "wind": "ريح", "bird": "طائر"]
        return map[identifier] ?? identifier
    }

    private static func classifySounds(audioURL: URL)
        -> [(time: Double, label: String, confidence: Double)] {
        guard let analyzer = try? SNAudioFileAnalyzer(url: audioURL),
              let request = try? SNClassifySoundRequest(
                classifierIdentifier: .version1)
        else { return [] }
        let observer = SoundObserver()
        guard (try? analyzer.add(request, withObserver: observer)) != nil
        else { return [] }
        analyzer.analyze()
        // دمج المتتابع من النوع نفسه، وسقف عرض.
        var merged: [(time: Double, label: String, confidence: Double)] = []
        for item in observer.found.sorted(by: { $0.time < $1.time }) {
            if let last = merged.last, last.label == item.label,
               item.time - last.time < 8 { continue }
            merged.append(item)
            if merged.count >= 40 { break }
        }
        return merged
    }

    private static func groupUtterances(
        _ segments: [(time: Double, end: Double, text: String, confidence: Double)]
    ) -> [(time: Double, text: String, confidence: Double)] {
        var utterances: [(time: Double, text: String, confidence: Double)] = []
        var current: (time: Double, end: Double, text: String, conf: [Double])?
        for segment in segments where !segment.text.trimmingCharacters(
            in: .whitespaces).isEmpty {
            if var open = current,
               segment.time - open.end <= 1.4, open.text.count < 320 {
                open.text += " " + segment.text
                open.end = segment.end
                open.conf.append(segment.confidence)
                current = open
            } else {
                if let open = current {
                    utterances.append((open.time, open.text,
                                       open.conf.reduce(0, +) / Double(max(1, open.conf.count))))
                }
                current = (segment.time, segment.end, segment.text,
                           [segment.confidence])
            }
        }
        if let open = current {
            utterances.append((open.time, open.text,
                               open.conf.reduce(0, +) / Double(max(1, open.conf.count))))
        }
        return utterances
    }

    // MARK: ادعاءات ومنهج وهوية من الكلام والنص وحدهما

    static func sentences(from text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if ".؟!؛\n".contains(character) {
                let trimmed = current.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                if trimmed.count >= 18 { parts.append(trimmed) }
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if rest.count >= 18 { parts.append(rest) }
        // بلا علامات ترقيم: قطع بطول مقروء حتى لا تضيع الادعاءات.
        if parts.isEmpty, text.count > 60 {
            var chunk = ""
            for word in text.split(separator: " ") {
                chunk += (chunk.isEmpty ? "" : " ") + word
                if chunk.count >= 220 {
                    parts.append(chunk)
                    chunk = ""
                }
            }
            if chunk.count >= 18 { parts.append(chunk) }
        }
        return parts
    }

    static let religiousMarkers = [
        "الله", "الرسول", "النبي", "القرآن", "القران", "الحديث",
        "السنة", "السنه", "التوحيد", "الشرك", "حلال", "حرام",
        "يجوز", "لا يجوز", "كافر", "الكفر", "الإيمان", "الايمان",
        "الصلاة", "الزكاة", "الصوم", "الحج", "البدعة", "البدعه",
        "الصحابة", "الصحابه", "العقيدة", "العقيده", "الفتوى",
        "الجهاد", "الشهيد", "آخر الزمان", "اخر الزمان",
        "علامات الساعة", "المهدي", "الدجال",
    ]

    static func isReligiousClaim(_ text: String) -> Bool {
        let value = LibraryStore.normalized(text)
        return religiousMarkers.contains {
            value.contains(LibraryStore.normalized($0))
        }
    }

    static func extractClaims(
        utterances: [(time: Double, text: String, confidence: Double)]
    ) -> [SheikhVideoClaim] {
        var scored: [(score: Int, claim: SheikhVideoClaim)] = []
        for utterance in utterances {
            for sentence in sentences(from: utterance.text) {
                let value = LibraryStore.normalized(sentence)
                var score = 0
                if isReligiousClaim(sentence) { score += 3 }
                for marker in ["يجب", "لا يجوز", "يجوز", "حرام", "حلال",
                               "الحق", "الباطل", "أقول", "اقول", "الحكم",
                               "الدليل", "ثبت", "لم يثبت", "كل", "أبدا",
                               "ابدا", "قطعا", "يقينا"] {
                    if value.contains(LibraryStore.normalized(marker)) {
                        score += 1
                    }
                }
                guard score >= 3 else { continue }
                scored.append((score, SheikhVideoClaim(
                    time: utterance.time,
                    text: String(sentence.prefix(340)),
                    religious: isReligiousClaim(sentence))))
            }
        }
        var seen = Set<String>()
        return scored.sorted { $0.score > $1.score }
            .filter { seen.insert(String(
                LibraryStore.normalized($0.claim.text).prefix(70))).inserted }
            .prefix(6).map { $0.claim }
            .sorted { ($0.time ?? 0) < ($1.time ?? 0) }
    }

    static func claims(fromText text: String) -> [SheikhVideoClaim] {
        extractClaims(utterances: sentences(from: text).enumerated().map {
            (time: Double($0.offset), text: $0.element, confidence: 1)
        }).map {
            SheikhVideoClaim(time: nil, text: $0.text,
                             religious: $0.religious)
        }
    }

    /// منهج المتكلم مما قاله فعلاً: عدّ إشارات الاستدلال، لا
    /// تزكية ولا ذم من عند التطبيق.
    static func methodSummary(_ transcript: String) -> String {
        guard transcript.count >= 40 else {
            return "لا كلام كافياً لوصف منهج المتكلم؛ لن أخترع منهجاً."
        }
        let value = LibraryStore.normalized(transcript)
        let signals: [(String, [String])] = [
            ("استدلال بآيات", ["قال الله", "قوله تعالى", "في القرآن", "في القران"]),
            ("استدلال بأحاديث", ["قال رسول الله", "قال النبي", "في الحديث", "رواه"]),
            ("نقل عن علماء", ["قال ابن", "قال الشيخ", "قال الإمام", "قال الامام", "العلماء"]),
            ("دعوى إجماع", ["الإجماع", "الاجماع", "اتفق العلماء"]),
            ("استدلال عقلي/واقعي", ["العقل", "المنطق", "الواقع", "التجربة", "التجربه"]),
            ("تحذير ورد", ["احذروا", "الرد على", "يرد على", "بدعة", "بدعه"]),
            ("قصص وأمثلة", ["قصة", "قصه", "مثال", "حكاية", "حكايه"]),
        ]
        var found: [String] = []
        for (label, markers) in signals {
            let count = markers.reduce(0) { sum, marker in
                sum + value.components(
                    separatedBy: LibraryStore.normalized(marker)).count - 1
            }
            if count > 0 { found.append("\(label) (\(count))") }
        }
        return found.isEmpty
            ? "لم تظهر في كلامه المفرغ إشارات منهج واضحة بعدّها؛ الوصف من ادعاءاته نفسها لا من عندي."
            : "إشارات منهجه في كلامه نفسه بعدّها: \(found.joined(separator: "، ")). هذا وصف لما قاله، لا تزكية ولا ذم."
    }

    /// مرشحو هوية من اسم مكتوب أو منطوق أو بيانات ملف فقط.
    /// تعدد المرشحين يعني «لم يثبت» وسؤال المستخدم.
    static func identityCandidates(
        title: String, artist: String?, ocr: [String],
        transcript: String
    ) -> [(name: String, evidence: String)] {
        var found: [(String, String)] = []
        func add(_ raw: String, _ evidence: String) {
            let name = cleanName(raw)
            guard name.split(separator: " ").count >= 2,
                  name.count >= 7, name.count <= 60,
                  !found.contains(where: {
                      LibraryStore.normalized($0.0)
                          == LibraryStore.normalized(name)
                  }) else { return }
            found.append((name, evidence))
        }
        if let artist { add(artist, "بيانات الملف") }
        let titlePatterns = [
            "(?:الشيخ|الدكتور|الأستاذ|الاستاذ|الإمام|الامام)\\s+([\\p{Arabic}]+(?:\\s+[\\p{Arabic}]+){1,3})",
        ]
        for pattern in titlePatterns {
            for name in captures(pattern, in: title) {
                add(name, "عنوان المقطع")
            }
            for line in ocr {
                for name in captures(pattern, in: line) {
                    add(name, "نص ظاهر في الإطار")
                }
            }
        }
        let introPatterns = [
            "(?:أنا|انا|معكم|أخوكم|اخوكم|محدثكم)\\s+(?:الشيخ\\s+|الدكتور\\s+)?([\\p{Arabic}]+(?:\\s+[\\p{Arabic}]+){1,3})",
            "(?:يقدمه|يقدمها|المحاضر|المتحدث)\\s+(?:الشيخ\\s+|الدكتور\\s+)?([\\p{Arabic}]+(?:\\s+[\\p{Arabic}]+){1,3})",
        ]
        for pattern in introPatterns {
            for name in captures(pattern, in: transcript) {
                add(name, "كلامه المفرغ")
            }
            for name in captures(pattern, in: title) {
                add(name, "عنوان المقطع")
            }
        }
        return Array(found.prefix(4))
    }

    private static func captures(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern)
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: text)
            else { return nil }
            return String(text[range])
        }
    }

    private static func cleanName(_ raw: String) -> String {
        var name = raw.trimmingCharacters(
            in: CharacterSet.whitespaces.union(
                CharacterSet(charactersIn: "«»\"'،.:؛؟?!()[]")))
        for stop in [" حفظه الله", " رحمه الله", " في ", " عن ", " إلى ",
                     " الى ", " من ", " على "] {
            if let range = name.range(of: stop) {
                name = String(name[..<range.lowerBound])
            }
        }
        let words = name.split(separator: " ").prefix(4)
        return words.joined(separator: " ")
    }

    /// عبارة دقيقة مميزة من كلامه للبحث عن هويته، لا وجهه.
    static func exactPhrase(_ transcript: String) -> String? {
        let candidates = sentences(from: transcript)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { sentence in
                let words = sentence.split(separator: " ").count
                return words >= 6 && words <= 16
                    && !sentence.contains("السلام عليكم")
            }
        return candidates.max { $0.count < $1.count }
            .map { String($0.prefix(160)) }
    }

    // MARK: نص رسمي خارج YouTube وفصول وروابط عامة

    /// تطابق صفحة خارجية مع عنوان المقطع: كلمات العنوان في
    /// عنوان الصفحة ونصها، ووسم تفريغ/رسمي. لا يثبت وحده أن
    /// النص كامل؛ يُعرض بدرجته ومصدره.
    static func officialTextMatch(videoTitle: String,
                                  record: ExternalRecord)
        -> (score: Double, strong: Bool) {
        let host = URL(string: record.urlString)?.host?.lowercased() ?? ""
        guard !host.contains("youtube"), !host.contains("youtu.be"),
              record.extracted == true else { return (0, false) }
        let titleTokens = Set(LibraryStore.tokens(videoTitle)
            .filter { $0.count >= 4 })
        guard titleTokens.count >= 2 else { return (0, false) }
        let page = LibraryStore.normalized(
            record.title + " " + (record.fullText ?? record.snippet))
        let hits = titleTokens.filter { page.contains($0) }.count
        let score = Double(hits) / Double(titleTokens.count)
        let marked = ["تفريغ", "النص الكامل", "نص المحاضرة",
                      "الموقع الرسمي", "صفحة رسمية", "transcript"]
            .contains { page.contains(LibraryStore.normalized($0)) }
        let length = (record.fullText ?? record.snippet).count
        return (score, score >= 0.6 && marked && length >= 800)
    }

    static func chapters(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: "(?:^|\\s)(\\d{1,2}:\\d{2}(?::\\d{2})?)\\s+([^\\n]{3,80}?)(?=\\s+\\d{1,2}:\\d{2}|$)")
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).prefix(12).compactMap {
            guard let time = Range($0.range(at: 1), in: text),
                  let label = Range($0.range(at: 2), in: text)
            else { return nil }
            return "\(text[time]) \(text[label])"
        }
    }

    static func publicLinks(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: "https?://[^\\s\\)\\]\"'<>]+") else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        return regex.matches(in: text, range: range).compactMap {
            guard let range = Range($0.range, in: text) else { return nil }
            let link = String(text[range])
            return seen.insert(link).inserted ? link : nil
        }.prefix(6).map { $0 }
    }

    // MARK: موت وشهادة ببوابة صارمة

    enum DeathGate {
        case unproven
        case dead
        case killedMatchingBooks
    }

    /// لا «رحمه الله» إلا بموت ثابت في مصدر يسميه، ولا
    /// «نحسبه شهيداً» إلا بقتل ثابت في سياق قتال/قصف/اغتيال
    /// وسجل من كتبه يصف الشهيد، وبلا ادعاء مخالف مثبت في
    /// المقطع. لقب إعلامي وحده لا يكفي، ولا جزم بما عند الله.
    static func deathGate(name: String, records: [ExternalRecord],
                          bookEvidence: [DisplayPassage],
                          hasContradiction: Bool) -> DeathGate {
        let nameTokens = LibraryStore.tokens(name).filter { $0.count >= 4 }
        func namesHim(_ record: ExternalRecord) -> Bool {
            let text = LibraryStore.normalized(
                record.title + " " + record.snippet)
            return nameTokens.filter { text.contains($0) }.count
                >= min(2, nameTokens.count)
        }
        let deathWords = ["توفي", "وفاة", "مات", "رحل عن", "نعي"]
        let killWords = ["قتل", "استشهد", "اغتيل", "قصف"]
        let contextWords = ["معركة", "معركه", "قصف", "اغتيال",
                            "في سبيل الله", "جبهة", "جبهه", "قتال"]
        var dead = false
        var killed = false
        for record in records where namesHim(record) {
            let text = LibraryStore.normalized(
                record.title + " " + record.snippet)
            if deathWords.contains(where: { text.contains($0) }) {
                dead = true
            }
            if killWords.contains(where: { text.contains($0) }),
               contextWords.contains(where: { text.contains($0) }) {
                killed = true
            }
        }
        let bookDescribes = bookEvidence.contains {
            LibraryStore.normalized($0.text).contains("شهيد")
        }
        if killed, bookDescribes, !hasContradiction {
            return .killedMatchingBooks
        }
        return dead || killed ? .dead : .unproven
    }

    static func isEndTimes(_ text: String) -> Bool {
        let value = LibraryStore.normalized(text)
        return ["اخر الزمان", "علامات الساعه", "المهدي", "الدجال",
                "ياجوج", "نزول عيسي", "الفتن", "اشراط الساعه"]
            .contains { value.contains($0) }
    }
}

// MARK: - ذاكرة خارجية معزولة للوقائع والأشخاص والادعاءات
//
// منفصلة في AlBayanExternal: واقعة وشخص وحدث وادعاء بتاريخ
// ومصدر وصلاحية، تُصحح عند التغير بنسخ القديم. لا تدخل
// الفهرس الديني ولا أوزان النواة الدينية ولا الاقتباسات؛
// الحكم الديني يبقى من القرآن وكتب المستخدم وحدها.

struct SheikhExternalFact: Codable, Identifiable {
    var id = UUID()
    var subject: String
    var predicate: String
    var value: String
    var sourceTitle: String
    var sourceURL: String
    var publishedDate: String?
    var fetchedAt = Date()
    var validUntil: Date?
    var superseded = false
}

@MainActor
final class SheikhExternalMemory {
    static let shared = SheikhExternalMemory()
    private(set) var facts: [SheikhExternalFact] = []

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask)[0]
            .appendingPathComponent("AlBayanExternal", isDirectory: true)
            .appendingPathComponent("external-memory.json")
    }

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(
            [SheikhExternalFact].self, from: data) {
            facts = decoded
        }
    }

    func remember(subject: String, predicate: String, value: String,
                  record: ExternalRecord, validDays: Int = 180) {
        let key = LibraryStore.normalized(subject + "|" + predicate)
        for index in facts.indices
        where LibraryStore.normalized(
            facts[index].subject + "|" + facts[index].predicate) == key
            && !facts[index].superseded
            && LibraryStore.normalized(facts[index].value)
                != LibraryStore.normalized(value) {
            facts[index].superseded = true
        }
        guard !facts.contains(where: {
            !$0.superseded
                && LibraryStore.normalized($0.subject + "|" + $0.predicate) == key
                && LibraryStore.normalized($0.value)
                    == LibraryStore.normalized(value)
        }) else { return }
        facts.append(SheikhExternalFact(
            subject: subject, predicate: predicate,
            value: String(value.prefix(400)),
            sourceTitle: record.title, sourceURL: record.urlString,
            publishedDate: record.publishedDate,
            validUntil: Calendar.current.date(
                byAdding: .day, value: validDays, to: Date())))
        facts = Array(facts.suffix(400))
        persist()
    }

    func current(subject: String) -> [SheikhExternalFact] {
        let value = LibraryStore.normalized(subject)
        return facts.filter {
            !$0.superseded
                && LibraryStore.normalized($0.subject) == value
                && ($0.validUntil.map { $0 > Date() } ?? true)
        }
    }

    func clear() {
        facts = []
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func persist() {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(facts) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
