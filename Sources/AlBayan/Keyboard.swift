// كيبورد CivilBoard كاملاً بكل ملحقاته لينقله مهندس إلى تطبيق «البيان»
// الاستعمال: GlobalKeyboardView(text: $text, title: "العنوان") { /* عند الإرسال */ }
// يحتاج إذنَي الميكروفون والتعرف على الكلام في App Settings داخل Swift Playgrounds.
// يجمع كما هي دون تغيير: KeyboardView + SpeechDictation + PageTextView (CustomTextView)
// + MathRenderer + TextFlow + TextStyleRun + إشعار إدراج الجدول.

import Foundation
import Combine
import AVFoundation
import Speech
import UIKit

// دُمج في «البيان» 2026-12-12 كما هو دون تغيير تخطيطه أو أزراره.
// تعديلات لازمة فقط: استيرادات ناقصة (Speech/AVFoundation/Combine)،
// إملاء داخل الجهاز فقط كما في Voice.swift، منع الإملاء أثناء المكالمة
// الحية أو كلام شيخ، وزر إملاء كبير خارجي عبر إشعار. شريط التنسيق
// والجدول يُخفى في مواضع النص العادي لأنه بلا هدف هناك.

extension Notification.Name {
    static let civilBoardInsertTable = Notification.Name("CivilBoard.InsertTable")
    /// زر الإملاء الكبير في شريط «البيان» حول الكيبورد؛ object هو عنوان الحقل.
    static let alBayanToggleDictation = Notification.Name("AlBayan.ToggleDictation")
}

extension UIColor {
    /// كانت في CivilBoard خارج الملف المرفق؛ أضيفت هنا حتى يكتمل الملف.
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

// ===== TextStyleRun (من BoardModels.swift) =====

struct TextStyleRun: Codable, Equatable {
    var location: Int
    var length: Int
    var isBold: Bool?
    var isItalic: Bool?
    var isUnderlined: Bool?
    var isStrikethrough: Bool?
    var colorHex: String?
    var fontName: String?
    var fontSize: CGFloat?

    var range: NSRange { NSRange(location: max(location, 0), length: max(length, 0)) }

    /// يزيح المجالات بعد استبدال نص (إدراج/حذف) حتى يبقى التنسيق على حروفه.
    static func adjusted(_ runs: [TextStyleRun], replacing range: NSRange, withLength newLength: Int) -> [TextStyleRun] {
        let delta = newLength - range.length
        var result: [TextStyleRun] = []
        for var run in runs {
            let start = run.location
            let end = run.location + run.length
            if end <= range.location {
                result.append(run)
            } else if start >= NSMaxRange(range) {
                run.location += delta
                result.append(run)
            } else {
                // تداخل مع الجزء المستبدَل: نقصّ ما حُذف ونبقي الباقي.
                let keepBefore = max(min(end, range.location) - start, 0)
                let keepAfterStart = max(start, NSMaxRange(range))
                let keepAfter = max(end - keepAfterStart, 0)
                if keepBefore > 0 {
                    var before = run
                    before.length = keepBefore
                    result.append(before)
                }
                if keepAfter > 0 {
                    var after = run
                    after.location = keepAfterStart + delta
                    after.length = keepAfter
                    result.append(after)
                }
            }
        }
        return result.filter { $0.length > 0 }
    }
}

// ===== KeyboardView.swift =====

import SwiftUI
import UIKit

extension UIResponder {

    private static weak var captured: UIResponder?

    static var focused: UIResponder? {
        captured = nil
        UIApplication.shared.sendAction(#selector(captureFocus), to: nil, from: nil, for: nil)
        return captured
    }

    @objc private func captureFocus() { UIResponder.captured = self }
}

struct KeySpec: Identifiable {
    let id: Int
    var main: String
    var top = ""
    var width: CGFloat = 158
    var alternates: [String] = []
}


/// رد فعل بصري ولمسي لأزرار الكيبورد غير الحروف (تنسيق/معادلات):
/// تكبير خفيف + تظليل بلون التمييز يبقى ~120ms بعد رفع الإصبع + اهتزاز خفيف.
struct ReactiveKeyButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 12
    func makeBody(configuration: Configuration) -> some View {
        ReactiveKeyBody(configuration: configuration, cornerRadius: cornerRadius)
    }
    private struct ReactiveKeyBody: View {
        let configuration: ButtonStyleConfiguration
        let cornerRadius: CGFloat
        @State private var lingering = false
        @State private var releaseTask: Task<Void, Never>?
        private var active: Bool { configuration.isPressed || lingering }
        var body: some View {
            configuration.label
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(Color.accentColor.opacity(active ? 0.45 : 0))
                        .allowsHitTesting(false)
                )
                .scaleEffect(active ? 1.08 : 1)
                .animation(.easeOut(duration: 0.08), value: active)
                .onChange(of: configuration.isPressed) { _, isPressed in
                    if isPressed {
                        releaseTask?.cancel()
                        lingering = false
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } else {
                        lingering = true
                        releaseTask?.cancel()
                        releaseTask = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(120))
                            guard !Task.isCancelled else { return }
                            lingering = false
                        }
                    }
                }
        }
    }
}

struct GlobalKeyboardView: View {

    @Binding var text: String
    var title: String = ""
    /// وضع المحادثة: الكتابة في النص المربوط فقط، لا في صفحة الملف.
    var usesBindingOnly: Bool = false
    var showsFormatBar: Bool = true
    /// يُمنع الإملاء أثناء المكالمة الحية أو استماع شيخ أو نطقه حتى لا يتعارض الميكروفون.
    var dictationEnabled: Bool = true
    /// مواضع الإرسال: Enter يرسل النص غير الفارغ بدل إدراج سطر جديد،
    /// دون تغيير تخطيط المفاتيح. وضع المعادلة يبقى على سلوكه.
    var onSubmit: (() -> Void)? = nil
    let onDone: () -> Void

    @AppStorage("CivilBoard.KeyboardArabic") private var isArabic = true
    @State private var isShifted = false
    @State private var activeRow = -1
    @State private var showsSymbols = false
    @StateObject private var dictation = SpeechDictation()
    @State private var fallbackBase: String?

    // وضع المعادلات (الكتابة والمعاينة داخل الكيبورد)
    @State private var equationMode = false
    @State private var latexText = ""
    @State private var latexCaret = 0
    @State private var savedArabic = true

    // أبعاد التصميم (وحدات على عرض 2576). تقليل ارتفاع الأزرار لا يغيّر حجم الحروف.
    private let normalTopHeight: CGFloat = 118
    private let equationTopHeight: CGFloat = 304
    private let firstRowHeight: CGFloat = 84
    private let otherRowHeight: CGFloat = 118

    /// (الرمز الظاهر، كود LaTeX، عدد الخطوات لإرجاع المؤشر إلى داخل الأقواس)
    private let snippets: [(String, String, Int)] = [
        ("×", "\\times ", 0), ("÷", "\\div ", 0), ("^", "^{}", 1), ("½", "\\frac{}{}", 3),
        ("√", "\\sqrt{}", 1), ("±", "\\pm ", 0), ("≠", "\\neq ", 0), ("≤", "\\leq ", 0),
        ("≥", "\\geq ", 0), ("∞", "\\infty ", 0), ("∑", "\\sum_{}^{} ", 4), ("∫", "\\int_{}^{} ", 4),
        ("_", "_{}", 1), ("π", "\\pi ", 0), ("θ", "\\theta ", 0), ("Δ", "\\Delta ", 0)
    ]

    private var canInsertEquation: Bool { !latexText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private let variants: [String: [String]] = [
        "ا": ["ا", "أ", "إ", "آ", "ٱ"], "و": ["و", "ؤ"], "ي": ["ي", "ئ", "ى"], "ه": ["ه", "ة", "ﻫ"],
        "ل": ["ل", "لا", "لأ", "لإ", "لآ"], "ك": ["ك", "گ"], "ف": ["ف", "ڤ"], "ب": ["ب", "پ"],
        "ج": ["ج", "چ"], "ز": ["ز", "ژ"], "a": ["a", "à", "á", "â", "ä"], "e": ["e", "è", "é", "ê", "ë"],
        "i": ["i", "î", "ï", "í"], "o": ["o", "ô", "ö", "ó"], "u": ["u", "û", "ü", "ú"], "c": ["c", "ç"]
    ]

    private func keys(_ mains: String, _ tops: String) -> [KeySpec] {
        let m = mains.unicodeScalars.split(separator: " ").map { String(String.UnicodeScalarView($0)) }
        let t = tops.unicodeScalars.split(separator: " ").map { String(String.UnicodeScalarView($0)) }
        return m.indices.map { KeySpec(id: $0 + 1, main: m[$0], top: t[$0] == "•" ? "" : t[$0]) }
    }

    private func symbolRow(_ names: String, leading: (String, CGFloat), trailing: String) -> [KeySpec] {
        var row: [KeySpec] = [KeySpec(id: 0, main: leading.0, width: leading.1)]
        for name in names.split(separator: " ") { row.append(KeySpec(id: row.count, main: String(name))) }
        row.append(KeySpec(id: row.count, main: trailing, width: 0))
        return row
    }

    private var symbolRows: [[KeySpec]] {
        var first: [KeySpec] = symbolRow("1 2 3 4 5 6 7 8 9 0 ، ,", leading: ("§", 158), trailing: "delete.left")
        first[0].width = 158
        let second = symbolRow("[ ] { } # % ^ * + = \\ |", leading: ("arrow.right.to.line", 253), trailing: "")
        let third = symbolRow("- / : ؛ ( ) $ & @ € ﷼ ~", leading: ("arrow.uturn.backward", 295), trailing: "return")
        var fourth = symbolRow("gap … . ، ؟ ! ' \" _ £", leading: ("arrow.uturn.forward", 383), trailing: "gap")
        fourth[1].width = 178
        let back: String = isArabic ? "ابج" : "abc"
        var fifth = symbolRow("", leading: ("globe", 233), trailing: "keyboard.chevron.compact.down")
        fifth.removeLast()
        let items: [(String, CGFloat)] = [(back, 233), ("mic", 233), (" ", 1040), (back, 361), ("keyboard.chevron.compact.down", 0)]
        for item in items { fifth.append(KeySpec(id: fifth.count, main: item.0, width: item.1)) }
        return [first, second, third, fourth, fifth]
    }

    private var rows: [[KeySpec]] {
        if showsSymbols { return symbolRows }
        let numbers = keys("§ 1 2 3 4 5 6 7 8 9 0 - =", isArabic ? "± ! @ # $ % ^ & * ( ) _ +" : "± ! @ $ £ % ^ & * ( ) _ +")
        let upper = isArabic ? keys("ض ص ث ق ف غ ع ه خ ح ج ة", "\u{64E} \u{64B} \u{650} \u{64D} \u{64F} \u{64C} \u{652} \u{651} [ ] { }")
            : keys("q w e r t y u i o p [ ]", "• • • • • • • • • • { }")
        let middle = isArabic ? keys("ش س ي ب ل ا ت ن م ك ؛ \\", "« » ى • • آ • ، , : \" |")
            : keys("a s d f g h j k l ; ' \\", "• • • • • • • • • : \" |")
        let lower = isArabic ? keys("- ظ ط ذ د ز ر و ، . /", "• ' • ئ ء أ إ ؤ > < ؟")
            : keys("` z x c v b n m , . /", "~ • • • • • • • < > ?")
        func key(_ id: Int, _ name: String, _ width: CGFloat) -> KeySpec { KeySpec(id: id, main: name, width: width) }
        var first: [KeySpec] = numbers
        first.append(key(99, "delete.left", 0))

        var second: [KeySpec] = [key(0, "arrow.right.to.line", 253)]
        second.append(contentsOf: upper)
        second.append(key(99, "", 0))

        let languageLabel: String = isArabic ? "abc" : "ابج"
        var third: [KeySpec] = [key(0, languageLabel, 295)]
        third.append(contentsOf: middle)
        third.append(key(99, "return", 0))

        var fourth: [KeySpec] = [key(0, "shift", 206)]
        fourth.append(contentsOf: lower)
        fourth.append(key(99, "shift", 0))

        var fifth: [KeySpec] = []
        fifth.append(key(0, "globe", 233))
        fifth.append(key(1, ".?123", 233))
        fifth.append(key(2, "mic", 233))
        fifth.append(key(3, " ", 1040))
        fifth.append(key(4, ".?123", 361))
        fifth.append(key(5, "keyboard.chevron.compact.down", 0))

        return [first, second, third, fourth, fifth]
    }

    private var designHeight: CGFloat {
        let top: CGFloat = equationMode ? equationTopHeight : (showsFormatBar ? normalTopHeight : 60)
        return top + firstRowHeight + 4 * otherRowHeight + 5 * 18 + 12
    }

    var body: some View {
        GeometryReader { proxy in
            let s: CGFloat = proxy.size.width / 2576
            VStack(spacing: 18 * s) {
                if equationMode {
                    equationPanel(s)
                } else {
                    VStack(spacing: 4 * s) {
                        ZStack {
                            Text((dictation.isListening ? "🎙 " : "") + title + (dictation.unavailable ? " — الإملاء داخل الجهاز غير متاح لهذه اللغة" : (!dictationEnabled ? " — الإملاء متوقف أثناء المكالمة أو كلام شيخ" : ""))).lineLimit(1).font(.system(size: 36 * s))
                            HStack {
                                EquationKeyButton(scale: s, action: { startEquation() })
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10 * s)
                        }
                        .frame(height: 60 * s)
                        if showsFormatBar { formatBar(s) }
                    }
                    .frame(height: (showsFormatBar ? normalTopHeight : 60) * s)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 18 * s) {
                        ForEach(row) { spec in
                            KeyCap(spec: spec, scale: s, height: rowHeight(index, s),
                                   shifted: isShifted, alternates: alternates(spec),
                                   highlighted: spec.main == "mic" && dictation.isListening,
                                   caretDragEnabled: !equationMode,
                                   onPress: { activeRow = index }, onInput: handle)
                                .opacity(spec.main == "gap" ? 0 : 1)
                        }
                    }
                    .zIndex(activeRow == index ? 1 : 0)
                }
            }
            .frame(width: proxy.size.width, height: designHeight * s, alignment: .top)
        }
        // العرض الكامل أولاً: بلا fixedSize كان aspectRatio(.fit) ينكمش
        // عرضاً حين يقيد الأب الارتفاع (محادثة + أزرار مكالمة)، فظهر
        // الكيبورد في ثلثي الشاشة. الآن يأخذ العرض المعروض كله وارتفاعه
        // منه، ومنطقة المحادثة القابلة للتمرير هي التي تتقلص لا الكيبورد.
        .frame(maxWidth: .infinity)
        .aspectRatio(2576.0 / designHeight, contentMode: .fit)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(uiColor: .systemGray5))
        .ignoresSafeArea(.container, edges: .horizontal)
        .environment(\.layoutDirection, .leftToRight)
        .layoutPriority(2)
        .onDisappear { dictation.stop() }
        .onChange(of: dictationEnabled) { _, enabled in
            if !enabled { dictation.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .alBayanToggleDictation)) { note in
            guard dictationEnabled, (note.object as? String) == title else { return }
            dictation.toggle(arabic: isArabic) { applyDictation($0, final: $1) }
        }
    }

    /// شريط تنسيق مثل Pages: يُطبَّق على الجزء المحدد من النص فقط.
    private func formatBar(_ s: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14 * s) {
                formatButton("bold", s) { CustomTextView.current?.toggleBold() }
                formatButton("italic", s) { CustomTextView.current?.toggleItalic() }
                formatButton("underline", s) { CustomTextView.current?.toggleUnderline() }
                formatButton("strikethrough", s) { CustomTextView.current?.toggleStrikethrough() }
                Menu {
                    Button("أسود") { CustomTextView.current?.applyTextColor(.black) }
                    Button("أحمر") { CustomTextView.current?.applyTextColor(.systemRed) }
                    Button("أزرق") { CustomTextView.current?.applyTextColor(.systemBlue) }
                    Button("أخضر") { CustomTextView.current?.applyTextColor(.systemGreen) }
                    Button("برتقالي") { CustomTextView.current?.applyTextColor(.systemOrange) }
                    Button("بنفسجي") { CustomTextView.current?.applyTextColor(.systemPurple) }
                } label: {
                    Image(systemName: "paintpalette").font(.system(size: 34 * s, weight: .medium)).frame(width: 64 * s, height: 48 * s).contentShape(Rectangle())
                }
                .buttonStyle(ReactiveKeyButtonStyle())
                Menu {
                    Button("Times New Roman (الافتراضي)") { CustomTextView.current?.applyFontName("TimesNewRomanPSMT") }
                    Button("Arial") { CustomTextView.current?.applyFontName("ArialMT") }
                    Button("Georgia") { CustomTextView.current?.applyFontName("Georgia") }
                    Button("Courier") { CustomTextView.current?.applyFontName("CourierNewPSMT") }
                    Button("Helvetica") { CustomTextView.current?.applyFontName("HelveticaNeue") }
                    Button("الافتراضي") { CustomTextView.current?.applyFontName(nil) }
                } label: {
                    Image(systemName: "textformat").font(.system(size: 34 * s, weight: .medium)).frame(width: 64 * s, height: 48 * s).contentShape(Rectangle())
                }
                .buttonStyle(ReactiveKeyButtonStyle())
                Menu {
                    ForEach([8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36], id: \.self) { size in
                        Button(size == 12 ? "12 (الافتراضي)" : "\(size)") { CustomTextView.current?.applyFontSize(CGFloat(size)) }
                    }
                } label: {
                    Text("12").font(.system(size: 30 * s, weight: .semibold)).frame(width: 64 * s, height: 48 * s).contentShape(Rectangle())
                }
                .buttonStyle(ReactiveKeyButtonStyle())
                formatButton("textformat.size.smaller", s) { CustomTextView.current?.adjustFontSize(by: -2) }
                formatButton("textformat.size.larger", s) { CustomTextView.current?.adjustFontSize(by: 2) }
                formatButton("list.bullet", s) { CustomTextView.current?.toggleList(numbered: false) }
                formatButton("list.number", s) { CustomTextView.current?.toggleList(numbered: true) }
                formatButton("tablecells", s) { NotificationCenter.default.post(name: .civilBoardInsertTable, object: nil) }
                formatButton("eraser", s) { CustomTextView.current?.clearFormatting() }
            }
            .padding(.horizontal, 16 * s)
            .foregroundStyle(Color.primary)
        }
        .frame(height: 52 * s)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func formatButton(_ icon: String, _ s: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 34 * s, weight: .medium)).frame(width: 64 * s, height: 48 * s).contentShape(Rectangle())
        }
        .buttonStyle(ReactiveKeyButtonStyle())
    }

    private func rowHeight(_ index: Int, _ scale: CGFloat) -> CGFloat {
        (index == 0 ? firstRowHeight : otherRowHeight) * scale
    }

    private func alternates(_ spec: KeySpec) -> [String] {
        if let list = variants[spec.main] { return isShifted ? list.map { $0.uppercased() } : list }
        return spec.top.isEmpty ? [] : [spec.main, spec.top]
    }

    // MARK: - Equation panel

    private func equationPanel(_ s: CGFloat) -> some View {
        VStack(spacing: 10 * s) {
            HStack(spacing: 14 * s) {
                Button { finishEquation(insert: true) } label: {
                    Text("إدراج")
                        .font(.system(size: 40 * s, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 230 * s, height: 100 * s)
                        .background(RoundedRectangle(cornerRadius: 18 * s).fill(canInsertEquation ? Color.orange : Color.orange.opacity(0.4)))
                }
                .buttonStyle(ReactiveKeyButtonStyle())

                ZStack {
                    RoundedRectangle(cornerRadius: 16 * s).fill(Color.white)
                    if canInsertEquation {
                        let rendered: MathRendered = MathRenderer.render(latex: latexText, fontSize: 60 * s)
                        Image(uiImage: rendered.image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: rendered.size.width, maxHeight: rendered.size.height)
                            .padding(10 * s)
                    } else {
                        Text("المعادلة").font(.system(size: 34 * s)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 150 * s)

                Button { finishEquation(insert: false) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 40 * s, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .frame(width: 130 * s, height: 100 * s)
                        .background(RoundedRectangle(cornerRadius: 18 * s).fill(Color.white))
                }
                .buttonStyle(ReactiveKeyButtonStyle())
            }
            .padding(.horizontal, 10 * s)

            HStack(spacing: 10 * s) {
                Text(latexDisplay)
                    .font(.system(size: 38 * s, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16 * s)
                    .frame(height: 70 * s)
                    .background(RoundedRectangle(cornerRadius: 14 * s).fill(Color.white))
                caretButton("chevron.left", s) { latexMove(-1) }
                caretButton("chevron.right", s) { latexMove(1) }
            }
            .padding(.horizontal, 10 * s)

            HStack(spacing: 8 * s) {
                ForEach(snippets.indices, id: \.self) { index in
                    Button {
                        latexInsert(snippets[index].1)
                        latexMove(-snippets[index].2)
                    } label: {
                        Text(snippets[index].0)
                            .font(.system(size: 38 * s))
                            .foregroundStyle(Color.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 64 * s)
                            .background(RoundedRectangle(cornerRadius: 12 * s).fill(Color.white))
                    }
                    .buttonStyle(ReactiveKeyButtonStyle())
                }
            }
            .padding(.horizontal, 10 * s)
        }
        .frame(height: equationTopHeight * s)
    }

    private func caretButton(_ icon: String, _ s: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 34 * s, weight: .semibold))
                .foregroundStyle(Color.primary)
                .frame(width: 110 * s, height: 70 * s)
                .background(RoundedRectangle(cornerRadius: 14 * s).fill(Color.white))
        }
        .buttonStyle(ReactiveKeyButtonStyle())
    }

    private var latexDisplay: String {
        let chars: [Character] = Array(latexText)
        let caret: Int = min(max(latexCaret, 0), chars.count)
        return String(chars[..<caret]) + "│" + String(chars[caret...])
    }

    private func latexInsert(_ value: String) {
        var chars: [Character] = Array(latexText)
        let caret: Int = min(max(latexCaret, 0), chars.count)
        let added: [Character] = Array(value)
        chars.insert(contentsOf: added, at: caret)
        latexText = String(chars)
        latexCaret = caret + added.count
    }

    private func latexDelete() {
        var chars: [Character] = Array(latexText)
        let caret: Int = min(max(latexCaret, 0), chars.count)
        guard caret > 0 else { return }
        chars.remove(at: caret - 1)
        latexText = String(chars)
        latexCaret = caret - 1
    }

    private func latexMove(_ delta: Int) {
        latexCaret = min(max(latexCaret + delta, 0), latexText.count)
    }

    private func startEquation() {
        savedArabic = isArabic
        isArabic = false
        showsSymbols = false
        isShifted = false
        equationMode = true
    }

    private func finishEquation(insert: Bool) {
        if insert, canInsertEquation {
            let trimmed: String = latexText.trimmingCharacters(in: .whitespacesAndNewlines)
            if usesBindingOnly {
                text.append(trimmed)
            } else if let view = (UIResponder.focused as? CustomTextView) ?? CustomTextView.current {
                view.insertEquation(trimmed)
            }
        }
        equationMode = false
        latexText = ""
        latexCaret = 0
        showsSymbols = false
        isArabic = savedArabic
    }

    private func handleEquationKey(_ value: String) {
        switch value {
        case "delete.left": latexDelete()
        case "shift": isShifted.toggle()
        case "globe": isArabic.toggle()
        case "abc", "ابج":
            if showsSymbols { showsSymbols = false } else { isArabic.toggle() }
        case ".?123": showsSymbols = true
        case "keyboard.chevron.compact.down":
            finishEquation(insert: false)
            onDone()
        case "return": finishEquation(insert: true)
        case "arrow.right.to.line", "arrow.uturn.backward", "arrow.uturn.forward", "mic", "", "gap": break
        default:
            latexInsert(value)
            isShifted = false
        }
    }

    // MARK: - Page typing

    private func handle(_ value: String) {
        if equationMode { handleEquationKey(value); return }
        switch value {
        case "delete.left":
            if !usesBindingOnly, let input = UIResponder.focused as? UIKeyInput { input.deleteBackward() }
            else if !text.isEmpty { text.removeLast() }
        case "shift": isShifted.toggle()
        case "globe": isArabic.toggle()
        case "abc", "ابج":
            if showsSymbols { showsSymbols = false } else { isArabic.toggle() }
        case ".?123": showsSymbols = true
        case "mic": if dictationEnabled { dictation.toggle(arabic: isArabic) { applyDictation($0, final: $1) } }
        case "arrow.uturn.backward": (UIResponder.focused as? CustomTextView)?.undoTyping()
        case "arrow.uturn.forward": (UIResponder.focused as? CustomTextView)?.redoTyping()
        case "return":
            if let onSubmit {
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { onSubmit() }
            } else {
                insert("\n")
            }
        case "arrow.right.to.line": insert("\t")
        case "keyboard.chevron.compact.down": onDone()
        case "", "gap": break
        default:
            insert(value)
            isShifted = false
        }
    }

    /// الإملاء الصوتي: يُكتب مباشرة في الأسطر (وليس داخل الكيبورد) ويُحدَّث أثناء الكلام.
    private func applyDictation(_ value: String, final: Bool) {
        if !usesBindingOnly, let view = UIResponder.focused as? CustomTextView {
            view.setDictation(value)
            if final { view.commitDictation() }
        } else {
            let base = fallbackBase ?? text
            fallbackBase = final ? nil : base
            text = base + value
        }
    }

    private func insert(_ value: String) {
        if !usesBindingOnly, let input = UIResponder.focused as? UIKeyInput { input.insertText(value) }
        else { text.append(value) }
    }
}

struct KeyCap: View {

    let spec: KeySpec
    let scale: CGFloat
    let height: CGFloat
    let shifted: Bool
    let alternates: [String]
    var highlighted: Bool = false
    var caretDragEnabled: Bool = true
    let onPress: () -> Void
    let onInput: (String) -> Void

    @State private var pressed = false
    @State private var lingering = false
    @State private var releaseTask: Task<Void, Never>?
    @State private var showsAlternates = false
    @State private var selection = 0
    @State private var holdTask: Task<Void, Never>?
    @State private var caretMode = false

    private var isSpace: Bool { spec.main == " " }
    private var isDelete: Bool { spec.main == "delete.left" }

    private var isSymbol: Bool { spec.main.count > 2 && spec.main.first?.isASCII == true && spec.main != "abc" && spec.main != ".?123" }

    private var output: String {
        if shifted && !spec.top.isEmpty { return spec.top }
        return shifted && spec.main.count == 1 ? spec.main.uppercased() : spec.main
    }

    /// التظليل يبقى ظاهراً أثناء الضغط و~120ms بعد رفع الإصبع ليرى عمر أين ضغط.
    private var isActive: Bool { (pressed || lingering) && spec.main != "gap" && !spec.main.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if !spec.top.isEmpty { Text(spec.top).font(.system(size: 36 * scale)) }
            if isSymbol { Image(systemName: spec.main).font(.system(size: 44 * scale)) }
            else { Text(spec.top.isEmpty ? spec.main.uppercased() : spec.main).font(.system(size: 46 * scale)) }
        }
        .foregroundStyle(isActive ? Color.white : Color.primary)
        .frame(maxWidth: keyWidth)
        .frame(height: height)
        .background(fill)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .overlay(
            RoundedRectangle(cornerRadius: corner)
                .stroke(isActive ? Color.accentColor : Color.clear, lineWidth: 3 * scale)
        )
        .scaleEffect(isActive ? 1.07 : 1)
        .shadow(color: isActive ? Color.accentColor.opacity(0.45) : Color.clear, radius: 10 * scale, y: 3 * scale)
        .animation(.easeOut(duration: 0.08), value: isActive)
        .overlay(alignment: .top) { popup }
        .zIndex(isActive ? 2 : 0)
        .gesture(pressGesture)
    }

    private var keyWidth: CGFloat {
        if spec.width == 0 { return CGFloat.infinity }
        return spec.width * scale
    }

    private var fill: Color { isActive ? Color.accentColor : (highlighted ? Color.red.opacity(0.35) : Color.white) }

    private var corner: CGFloat { scale * 16 }

    /// بالون معاينة مثل كيبورد iOS: الحرف كبيراً فوق المفتاح أثناء الضغط.
    @ViewBuilder private var previewBalloon: some View {
        if pressed && !showsAlternates && !caretMode && spec.main != "gap" && !spec.main.isEmpty {
            VStack(spacing: 0) {
                if isSymbol {
                    Image(systemName: spec.main).font(.system(size: 64 * scale, weight: .medium))
                } else if isSpace {
                    Text("مسافة").font(.system(size: 52 * scale, weight: .semibold))
                } else {
                    Text(output).font(.system(size: 84 * scale, weight: .semibold))
                }
            }
            .foregroundStyle(Color.primary)
            .frame(minWidth: 150 * scale)
            .frame(height: 170 * scale)
            .padding(.horizontal, 24 * scale)
            .background(
                RoundedRectangle(cornerRadius: 28 * scale)
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.28), radius: 10 * scale, y: 4 * scale)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28 * scale)
                    .stroke(Color.accentColor, lineWidth: 3 * scale)
            )
            .fixedSize()
            .offset(y: -(height + 14 * scale))
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    @ViewBuilder private var popup: some View {
        ZStack {
            previewBalloon
            if showsAlternates {
            HStack(spacing: 0) {
                ForEach(alternates.indices, id: \.self) { i in
                    Text(alternates[i]).font(.system(size: 56 * scale))
                        .frame(width: 130 * scale, height: 140 * scale)
                        .background(i == selection ? Color.accentColor : Color.white)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20 * scale))
            .shadow(radius: 6)
            .fixedSize()
            .offset(y: -(height + 12 * scale))
            }
        }
    }

    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in changed(value.translation) }
            .onEnded { value in ended(value.translation) }
    }

    private func changed(_ translation: CGSize) {
        if !pressed { begin() }
        if caretMode {
            (UIResponder.focused as? CustomTextView)?.dragCaret(by: translation)
            return
        }
        guard showsAlternates else { return }
        let unit: CGFloat = scale * 80
        let ratio: CGFloat = translation.width / unit
        let middle: Int = alternates.count / 2
        let proposed: Int = middle.advanced(by: Int(ratio.rounded()))
        let last: Int = alternates.count.advanced(by: -1)
        selection = min(max(proposed, 0), last)
    }

    private func ended(_ translation: CGSize) {
        holdTask?.cancel()
        holdTask = nil
        if caretMode {
            (UIResponder.focused as? CustomTextView)?.endCaretDrag()
            caretMode = false
            pressed = false
            lingerHighlight()
            return
        }
        if isDelete {
            pressed = false
            lingerHighlight()
            return
        }
        let flicked: Bool = translation.height > 20 && !spec.top.isEmpty
        if showsAlternates { onInput(alternates[selection]) }
        else if flicked { onInput(spec.top) }
        else { onInput(output) }
        pressed = false
        showsAlternates = false
        lingerHighlight()
    }

    /// يُبقي تظليل المفتاح ~120ms بعد رفع الإصبع.
    private func lingerHighlight() {
        lingering = true
        releaseTask?.cancel()
        releaseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            lingering = false
        }
    }

    private func begin() {
        releaseTask?.cancel()
        lingering = false
        pressed = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onPress()
        if isDelete {
            // الحذف: يحذف فوراً، وعند الاستمرار بالضغط يتكرر الحذف ويتسارع.
            onInput("delete.left")
            holdTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(380))
                var count: Int = 0
                while !Task.isCancelled {
                    onInput("delete.left")
                    count += 1
                    let delay: Int = count > 12 ? 35 : 70
                    try? await Task.sleep(for: .milliseconds(delay))
                }
            }
            return
        }
        if isSpace && caretDragEnabled {
            // ضغطة مطوّلة على المسافة ثم سحب = تحريك موضع الكتابة في أي مكان من الصفحة
            holdTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                caretMode = true
                (UIResponder.focused as? CustomTextView)?.beginCaretDrag()
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            return
        }
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, !alternates.isEmpty else { return }
            selection = alternates.count / 2
            showsAlternates = true
        }
    }
}

struct EquationKeyButton: View {

    let scale: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8 * scale) {
                Image(systemName: "function").font(.system(size: 36 * scale, weight: .medium))
                Text("معادلة").font(.system(size: 32 * scale, weight: .medium))
            }
            .padding(.horizontal, 22 * scale)
            .frame(height: 50 * scale)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14 * scale))
            .foregroundStyle(Color.primary)
        }
        .buttonStyle(ReactiveKeyButtonStyle())
    }
}

// ===== SpeechDictation.swift =====

@preconcurrency import AVFoundation
@preconcurrency import Speech
import SwiftUI

extension Notification.Name {
    /// يُرسل عندما يعدّل المستخدم النص يدويًا أثناء الإملاء، ليبدأ الإملاء مقطعًا جديدًا من موضع المؤشر.
    static let dictationInterrupted = Notification.Name("CivilBoard.dictationInterrupted")
}

/// يحمل طلب التعرّف الحالي بشكل آمن بين الخيوط، حتى نبدّل الطلب دون إيقاف الميكروفون.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ value: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); request = value; lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let current = request; lock.unlock()
        current?.append(buffer)
    }
}

@MainActor
final class SpeechDictation: ObservableObject {

    @Published private(set) var isListening = false
    @Published private(set) var transcript = ""
    /// لا نموذج داخل الجهاز لهذه اللغة؛ لا نرسل الصوت إلى شبكة.
    @Published private(set) var unavailable = false

    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private var recognizer: SFSpeechRecognizer?
    private var currentRequest: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var emptyRestarts = 0
    private var starting = false
    private var observers: [NSObjectProtocol] = []

    /// (النص، هل هو نهائي). غير النهائي يستبدل النص المؤقت السابق في السطر.
    private var onUpdate: ((String, Bool) -> Void)?

    // MARK: - Public

    func toggle(arabic: Bool, onUpdate: @escaping (String, Bool) -> Void) {
        if isListening || starting { stop(); return }
        unavailable = false
        self.onUpdate = onUpdate
        starting = true
        Task { await start(locale: arabic ? "ar-SA" : "en-US") }
    }

    func stop() {
        starting = false
        guard isListening else { return }
        isListening = false
        generation += 1
        removeObservers()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        box.set(nil)
        currentRequest?.endAudio()
        currentRequest = nil
        task?.cancel()
        task = nil
        commit()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Start

    private func start(locale: String) async {
        defer { starting = false }
        guard await Self.authorized(), await AVAudioApplication.requestRecordPermission(), starting,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)), recognizer.isAvailable else { return }
        guard recognizer.supportsOnDeviceRecognition else { unavailable = true; return }
        self.recognizer = recognizer
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .videoRecording, options: [.mixWithOthers, .defaultToSpeaker])
            try session.setActive(true)
            installTap()
            engine.prepare()
            try engine.start()
            isListening = true
            emptyRestarts = 0
            addObservers()
            beginTask()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
        }
    }

    // MARK: - Recognition loop (لا يتوقف إلا بضغطة المايك)

    private func beginTask() {
        guard isListening, let recognizer else { return }
        generation += 1
        let id = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        currentRequest = request
        box.set(request)
        task = Self.recognize(recognizer, request) { [weak self] text, segmentEnded, finished in
            Task { @MainActor in self?.handle(text, segmentEnded, finished, id) }
        }
    }

    private func handle(_ text: String, _ segmentEnded: Bool, _ finished: Bool, _ id: Int) {
        guard isListening, id == generation else { return }
        if !text.isEmpty {
            transcript = text
            emptyRestarts = 0
            onUpdate?(text, false)          // يُكتب مباشرة في السطر أثناء الكلام
        }
        guard segmentEnded || finished else { return }
        let hadText = !transcript.isEmpty
        commit()
        restartTask(hadText: hadText)
    }

    private func restartTask(hadText: Bool) {
        currentRequest?.endAudio()
        task?.cancel()
        task = nil
        currentRequest = nil
        box.set(nil)
        generation += 1                      // يُبطل أي نتيجة متأخرة من المهمة القديمة
        let id = generation
        if hadText { emptyRestarts = 0 } else { emptyRestarts += 1 }
        if emptyRestarts > 8 { stop(); return }
        let delay: Int = hadText ? 0 : 300
        Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            guard self.isListening, id == self.generation else { return }
            self.beginTask()
        }
    }

    private func commit() {
        let value = transcript
        transcript = ""
        if !value.isEmpty { onUpdate?(value + " ", true) }
    }

    // MARK: - Audio engine recovery

    private func installTap() {
        let node = engine.inputNode
        node.removeTap(onBus: 0)
        Self.tap(node, into: box)
    }

    private func recoverEngine() {
        guard isListening else { return }
        installTap()
        engine.prepare()
        try? engine.start()
    }

    private func addObservers() {
        removeObservers()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.recoverEngine() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.ended.rawValue else { return }
            Task { @MainActor in self?.recoverEngine() }
        })
        observers.append(center.addObserver(forName: .dictationInterrupted, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isListening else { return }
                self.transcript = ""
                self.restartTask(hadText: true)
            }
        })
    }

    private func removeObservers() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }

    // MARK: - Helpers

    nonisolated private static func authorized() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    nonisolated private static func tap(_ node: AVAudioInputNode, into box: RequestBox) {
        node.installTap(onBus: 0, bufferSize: 1024, format: node.outputFormat(forBus: 0)) { buffer, _ in
            box.append(buffer)
        }
    }

    nonisolated private static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                              handler: @escaping @Sendable (String, Bool, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text: String = result?.bestTranscription.formattedString ?? ""
            let segmentEnded: Bool = result?.speechRecognitionMetadata != nil
            let finished: Bool = error != nil || (result?.isFinal ?? false)
            handler(text, segmentEnded, finished)
        }
    }
}

// ===== PageTextView.swift =====

import UIKit

class CustomTextView: UITextView {
    static var pendingPoint: CGPoint?
    /// حقل الكتابة النشط (لإدراج المعادلات من نافذة أخرى).
    static weak var current: CustomTextView?
    /// أثناء فتح نافذة المعادلات لا نُرجع التركيز تلقائياً لحقل الصفحة.
    static var focusSuspended = false
    var onTextChange: ((String) -> Void)?
    /// تنسيقات الأجزاء المحددة (ألوان/خطوط/عريض...) وتُحفظ مع النص.
    var styleRuns: [TextStyleRun] = []
    var onStyleRunsChange: (([TextStyleRun]) -> Void)?
    /// ضغطة مطوّلة على سطر فارغ (بإحداثيات الحقل) أثناء أداة التحديد لإدراج صورة.
    var onBlankLongPress: ((CGPoint) -> Void)?
    var baseFont = UIFont.systemFont(ofSize: 16)
    var spacing: CGFloat = 1.5
    private var undoStack: [String] = []
    private var redoStack: [String] = []
    private var undoRunsStack: [[TextStyleRun]] = []
    private var redoRunsStack: [[TextStyleRun]] = []
    private var dictationStart: Int?
    private var dictationLength = 0
    private var selectionPress: UILongPressGestureRecognizer?
    private var caretPan: UIPanGestureRecognizer?
    private var caretDragOrigin: CGPoint?
    private var caretDragScale: CGFloat = 1
    /// عند التفعيل تمر لمسات Apple Pencil عبر الحقل إلى لوحة الكتابة اليدوية تحته.
    var passPencil = false
    private var selectionAnchor: NSRange?

    // MARK: - Dictation (يكتب مباشرة في الأسطر)

    /// يستبدل النص المؤقت للإملاء الحالي بالنص الجديد في موضع المؤشر.
    func setDictation(_ value: String) {
        let current: NSString = (text ?? "") as NSString
        let start: Int
        var replaced: Int
        if let existing = dictationStart {
            start = min(existing, current.length)
            replaced = dictationLength
        } else {
            start = min(selectedRange.location, current.length)
            replaced = selectedRange.length
        }
        replaced = min(replaced, current.length - start)
        let result: String = current.replacingCharacters(in: NSRange(location: start, length: replaced), with: value)
        if measure(result) > bounds.height.rounded(.up) {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        if dictationStart == nil { undoStack.append(text); undoRunsStack.append(styleRuns); redoStack.removeAll(); redoRunsStack.removeAll() }
        let length: Int = (value as NSString).length
        dictationStart = start
        dictationLength = length
        text = result
        selectedRange = NSRange(location: start + length, length: 0)
        restyle()
        onTextChange?(result)
    }

    /// يثبّت النص الحالي ويبدأ مقطع إملاء جديد بعده.
    func commitDictation() {
        dictationStart = nil
        dictationLength = 0
    }

    private func interruptDictation() {
        guard dictationStart != nil else { return }
        commitDictation()
        NotificationCenter.default.post(name: .dictationInterrupted, object: nil)
    }

    func undoTyping() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(text)
        redoRunsStack.append(styleRuns)
        styleRuns = undoRunsStack.popLast() ?? styleRuns
        apply(previous)
        onStyleRunsChange?(styleRuns)
    }

    func redoTyping() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(text)
        undoRunsStack.append(styleRuns)
        styleRuns = redoRunsStack.popLast() ?? styleRuns
        apply(next)
        onStyleRunsChange?(styleRuns)
    }

    private func apply(_ value: String) {
        text = value
        restyle()
        onTextChange?(value)
    }

    private var arabic: Bool { UserDefaults.standard.object(forKey: "CivilBoard.KeyboardArabic") as? Bool ?? true }
    private var lineHeight: CGFloat { baseFont.pointSize * spacing }

    private func measure(_ value: String) -> CGFloat {
        var padded: String = value
        if value.isEmpty || value.hasSuffix("\n") { padded.append(" ") }
        let styled = TextFlow.attributed(padded, font: baseFont, spacing: spacing, color: .clear, arabic: arabic)
        return styled.boundingRect(with: CGSize(width: bounds.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil).height
    }

    private var appliedStyleKey = ""

    private func currentStyleKey() -> String { "\(baseFont.pointSize)|\(spacing)|\(arabic)|\(text ?? "")|\(styleRuns.count)|\(styleRuns.map { "\($0.location)-\($0.length)-\($0.colorHex ?? "")-\($0.fontName ?? "")" }.joined(separator: ","))" }

    /// يعيد التنسيق فقط عند تغيّر النص أو الخط أو التباعد أو اللغة (أسرع بكثير من إعادة التنسيق عند كل تحديث).
    func restyleIfNeeded() {
        if currentStyleKey() != appliedStyleKey { restyle() }
    }

    func refreshTypingAttributes() {
        let source = (text ?? "") as NSString
        let line = source.substring(with: source.paragraphRange(for: NSRange(location: min(selectedRange.location, source.length), length: 0)))
        typingAttributes = TextFlow.attributes(line, font: baseFont, spacing: spacing, color: .clear, arabic: arabic)
    }

    func restyle() {
        defer { appliedStyleKey = currentStyleKey() }
        textContainerInset = UIEdgeInsets(top: TextFlow.baselineShift(font: baseFont, spacing: spacing), left: 0, bottom: 0, right: 0)
        let selection = selectedRange
        textStorage.setAttributedString(TextFlow.attributed(text, font: baseFont, spacing: spacing, color: .clear, arabic: arabic))
        selectedRange = selection
        contentOffset = .zero
        let source = text as NSString
        let line = source.substring(with: source.paragraphRange(for: NSRange(location: min(selection.location, source.length), length: 0)))
        typingAttributes = TextFlow.attributes(line, font: baseFont, spacing: spacing, color: .clear, arabic: arabic)
    }

    private func adjustedInput(_ value: String) -> String {
        guard value == " ", let range: UITextRange = selectedTextRange else { return value }
        let caretX: CGFloat = caretRect(for: range.end).midX
        let style: NSParagraphStyle? = typingAttributes[.paragraphStyle] as? NSParagraphStyle
        var remaining: CGFloat = bounds.width - caretX
        if style?.baseWritingDirection == NSWritingDirection.rightToLeft { remaining = caretX }
        let limit: CGFloat = baseFont.pointSize
        if remaining < limit { return "\n" }
        return value
    }

    override func insertText(_ value: String) {
        interruptDictation()
        let input: String = adjustedInput(value)
        let current: NSString = (text ?? "") as NSString
        let selection: NSRange = selectedRange
        var result: String = current.replacingCharacters(in: selection, with: input)
        let inputLength: Int = (input as NSString).length
        let caret: Int = selection.location + inputLength
        let maximumHeight: CGFloat = bounds.height.rounded(.up)

        while measure(result) > maximumHeight {
            let length: Int = (result as NSString).length
            if length <= caret || !result.hasSuffix("\n") { break }
            result.removeLast()
        }

        if measure(result) > maximumHeight {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }

        pushUndo(text)
        redoStack.removeAll()
        redoRunsStack.removeAll()
        styleRuns = TextStyleRun.adjusted(styleRuns, replacing: selection, withLength: inputLength)
        text = result
        selectedRange = NSRange(location: caret, length: 0)
        restyle()
        onTextChange?(result)
        onStyleRunsChange?(styleRuns)
    }

    override func deleteBackward() {
        interruptDictation()
        // الضغط على الحذف بعد معادلة يحذفها كاملة.
        let source: NSString = (text ?? "") as NSString
        let selection: NSRange = selectedRange
        if selection.length == 0, selection.location > 0, selection.location <= source.length,
           source.character(at: selection.location - 1) == TextFlow.equationEndUnit {
            let ranges: [NSRange] = TextFlow.equationRanges(in: source)
            if let marker = ranges.first(where: { NSMaxRange($0) == selection.location }) { selectedRange = marker }
        }
        let deleting = selectedRange.length > 0 ? selectedRange
            : NSRange(location: max(selectedRange.location - 1, 0), length: selectedRange.location > 0 ? 1 : 0)
        pushUndo(text)
        styleRuns = TextStyleRun.adjusted(styleRuns, replacing: deleting, withLength: 0)
        super.deleteBackward()
        restyle()
        onTextChange?(text)
        onStyleRunsChange?(styleRuns)
    }

    private func pushUndo(_ value: String?) {
        undoStack.append(value ?? "")
        undoRunsStack.append(styleRuns)
        if undoStack.count > 200 {
            undoStack.removeFirst(undoStack.count - 200)
            undoRunsStack.removeFirst(max(undoRunsStack.count - 200, 0))
        }
    }

    // MARK: - Focus

    override func becomeFirstResponder() -> Bool {
        let accepted: Bool = super.becomeFirstResponder()
        if accepted { CustomTextView.current = self }
        return accepted
    }

    // MARK: - Equations

    /// يدرج معادلة LaTeX عند موضع المؤشر (أو يستبدل النص المحدد) ضمن السطر ويكمل الكتابة بعدها.
    func insertEquation(_ latex: String) {
        let trimmed: String = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !isFirstResponder { _ = becomeFirstResponder() }
        insertText(TextFlow.equationToken(trimmed))
    }

    /// يمنع وقوف المؤشر أو أطراف التحديد داخل كود المعادلة المخفي.
    func snapSelectionOutOfEquations() {
        let source: NSString = (text ?? "") as NSString
        let ranges: [NSRange] = TextFlow.equationRanges(in: source)
        if ranges.isEmpty { return }
        let current: NSRange = selectedRange
        var start: Int = current.location
        var end: Int = NSMaxRange(current)
        for range in ranges {
            let lower: Int = range.location
            let upper: Int = NSMaxRange(range)
            if current.length == 0 {
                if start > lower && start < upper {
                    let target: Int = (start - lower) < (upper - start) ? lower : upper
                    start = target
                    end = target
                }
            } else {
                if start > lower && start < upper { start = lower }
                if end > lower && end < upper { end = upper }
            }
        }
        let result = NSRange(location: start, length: max(end - start, 0))
        if result != current { selectedRange = result }
    }

    // MARK: - Selection (ضغطة مطوّلة ثم سحب لتحديد نص أكبر)

    func installSelectionGestures() {
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handleSelectionPress(_:)))
        press.minimumPressDuration = 0.3
        press.allowableMovement = 12
        selectionPress = press
        addGestureRecognizer(press)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === selectionPress { return true }
        if gestureRecognizer === caretPan {
            let point: CGPoint = gestureRecognizer.location(in: self)
            return selectedRange.length == 0 && isNearCaret(point)
        }
        // نعطّل ضغطة النظام المطوّلة حتى لا تتعارض مع التحديد المخصص.
        if gestureRecognizer is UILongPressGestureRecognizer { return false }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    // MARK: - Pencil pass-through

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if passPencil, let touch = event?.allTouches?.first, touch.type == .pencil { return nil }
        return super.hitTest(point, with: event)
    }

    // MARK: - Caret dragging (بالإصبع، أو بالضغط المطوّل على زر المسافة ثم السحب)

    func installCaretPan() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleCaretPan(_:)))
        pan.maximumNumberOfTouches = 1
        caretPan = pan
        addGestureRecognizer(pan)
    }

    private func isNearCaret(_ point: CGPoint) -> Bool {
        guard let range = selectedTextRange else { return false }
        let rect: CGRect = caretRect(for: range.end)
        let reach: CGFloat = max(lineHeight, 24)
        return abs(point.x - rect.midX) < reach && abs(point.y - rect.midY) < reach
    }

    @objc func handleCaretPan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            interruptDictation()
            let point: CGPoint = gesture.location(in: self)
            placeCaret(at: CGPoint(x: min(max(point.x, 0), bounds.width - 1), y: min(max(point.y, 0), bounds.height - 1)), createsLines: false)
        default:
            snapSelectionOutOfEquations()
        }
    }

    private func pageScale() -> CGFloat {
        let origin: CGPoint = convert(CGPoint.zero, to: nil)
        let unit: CGPoint = convert(CGPoint(x: 100, y: 0), to: nil)
        let scale: CGFloat = hypot(unit.x - origin.x, unit.y - origin.y) / 100
        return scale > 0.01 ? scale : 1
    }

    func beginCaretDrag() {
        interruptDictation()
        guard let range = selectedTextRange else { return }
        let rect: CGRect = caretRect(for: range.end)
        caretDragOrigin = CGPoint(x: rect.midX, y: rect.midY)
        caretDragScale = pageScale()
    }

    func dragCaret(by translation: CGSize) {
        guard let origin = caretDragOrigin else { return }
        let target = CGPoint(x: origin.x + translation.width / caretDragScale, y: origin.y + translation.height / caretDragScale)
        placeCaret(at: CGPoint(x: min(max(target.x, 0), bounds.width - 1), y: min(max(target.y, 0), bounds.height - 1)), createsLines: false)
    }

    func endCaretDrag() {
        caretDragOrigin = nil
        snapSelectionOutOfEquations()
    }

    // MARK: - Handwriting → text

    /// يدرج نصاً متعرَّفاً عليه من خط اليد عند النقطة (بإحداثيات الحقل) مع مسافات تفصله عن الكلمات المجاورة.
    func insertRecognized(_ value: String, at point: CGPoint) {
        placeCaret(at: point)
        let source: NSString = (text ?? "") as NSString
        let caret: Int = min(selectedRange.location, source.length)
        var insertion: String = value
        func isBreak(_ unit: unichar) -> Bool { unit == 0x20 || unit == 0x0A || unit == 0x09 || unit == 0xA0 }
        if caret > 0, !isBreak(source.character(at: caret - 1)) { insertion = " " + insertion }
        if caret < source.length, !isBreak(source.character(at: caret)) { insertion += " " }
        insertText(insertion)
    }

    @objc func handleSelectionPress(_ gesture: UILongPressGestureRecognizer) {
        let point: CGPoint = gesture.location(in: self)
        switch gesture.state {
        case .began:
            if let forward = onBlankLongPress, isBlankArea(point) {
                selectionAnchor = nil
                forward(point)
                return
            }
            interruptDictation()
            if !isFirstResponder { _ = becomeFirstResponder() }
            guard let position = closestPosition(to: point) else { return }
            let index: Int = offset(from: beginningOfDocument, to: position)
            let range: NSRange = wordRange(around: index)
            selectionAnchor = range
            selectedRange = range
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .changed:
            guard let anchor = selectionAnchor, let position = closestPosition(to: point) else { return }
            let index: Int = offset(from: beginningOfDocument, to: position)
            let start: Int = min(anchor.location, index)
            let end: Int = max(NSMaxRange(anchor), index)
            let proposed = NSRange(location: start, length: end - start)
            if proposed != selectedRange { selectedRange = proposed }
        default:
            selectionAnchor = nil
            snapSelectionOutOfEquations()
        }
    }

    /// هل النقطة على سطر لا يحتوي نصاً (فارغ أو أسفل آخر سطر مكتوب)؟
    private func isBlankArea(_ point: CGPoint) -> Bool {
        let value: String = text ?? ""
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        let height: CGFloat = lineHeight
        let usedRows: Int = max(Int((measure(value) / height).rounded()), 1)
        return Int(point.y / height) >= usedRows
    }

    private func wordRange(around index: Int) -> NSRange {
        let source: NSString = (text ?? "") as NSString
        let length: Int = source.length
        if length == 0 { return NSRange(location: 0, length: 0) }
        let wordSet: CharacterSet = CharacterSet.alphanumerics.union(CharacterSet.nonBaseCharacters)
        func isWordUnit(_ position: Int) -> Bool {
            guard let scalar = Unicode.Scalar(source.character(at: position)) else { return false }
            return wordSet.contains(scalar)
        }
        var start: Int = min(max(index, 0), length)
        var end: Int = start
        while start > 0 && isWordUnit(start - 1) { start -= 1 }
        while end < length && isWordUnit(end) { end += 1 }
        if start == end {
            if index < length { return NSRange(location: index, length: 1) }
            return NSRange(location: length - 1, length: 1)
        }
        return NSRange(location: start, length: end - start)
    }

    @objc func handleLineTap(_ gesture: UITapGestureRecognizer) { placeCaret(at: gesture.location(in: self)) }

    func placeCaret(at point: CGPoint, createsLines: Bool = true) {
        interruptDictation()
        let height: CGFloat = lineHeight
        let pageRows: CGFloat = bounds.height / height
        let tappedRow: CGFloat = point.y / height
        let usedRows: CGFloat = measure(text) / height
        let last: Int = max(Int(pageRows).advanced(by: -1), 0)
        let target: Int = min(max(Int(tappedRow), 0), last)
        let used: Int = max(Int(usedRows.rounded()), 1)
        if target >= used && !createsLines {
            selectedRange = NSRange(location: (text as NSString).length, length: 0)
        } else if target >= used {
            let missing: Int = used.distance(to: target).advanced(by: 1)
            let breaks: String = String(repeating: "\n", count: missing)
            text = (text ?? "").appending(breaks)
            selectedRange = NSRange(location: (text as NSString).length, length: 0)
            onTextChange?(text)
        } else if let position = closestPosition(to: point) {
            selectedTextRange = textRange(from: position, to: position)
        }
        restyle()
        snapSelectionOutOfEquations()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let point = CustomTextView.pendingPoint, bounds.height > 0 else { return }
        CustomTextView.pendingPoint = nil
        DispatchQueue.main.async { self.placeCaret(at: point) }
    }
}

// MARK: - Rich text formatting (تنسيق الجزء المحدد فقط، مثل Pages)

extension CustomTextView {

    /// المجال المستهدف: التحديد الحالي، أو الكلمة عند المؤشر إن لم يوجد تحديد.
    private var formattingRange: NSRange {
        if selectedRange.length > 0 { return selectedRange }
        let length = (text as NSString).length
        guard length > 0 else { return NSRange(location: 0, length: 0) }
        return wordRangePublic(around: min(selectedRange.location, length - 1))
    }

    private func wordRangePublic(around index: Int) -> NSRange {
        let source = text as NSString
        var start = min(max(index, 0), source.length)
        var end = start
        func isWord(_ position: Int) -> Bool {
            guard position >= 0, position < source.length,
                  let scalar = Unicode.Scalar(source.character(at: position)) else { return false }
            return CharacterSet.alphanumerics.union(CharacterSet.nonBaseCharacters).contains(scalar)
        }
        while start > 0 && isWord(start - 1) { start -= 1 }
        while end < source.length && isWord(end) { end += 1 }
        if start == end { return NSRange(location: min(index, max(source.length - 1, 0)), length: source.length > 0 ? 1 : 0) }
        return NSRange(location: start, length: end - start)
    }

    private func mutateRuns(_ mutate: (inout TextStyleRun) -> Void) {
        let range = formattingRange
        guard range.length > 0 else { return }
        pushUndo(text)
        redoStack.removeAll()
        var run = TextStyleRun(location: range.location, length: range.length)
        // وراثة التنسيق الحالي على المجال حتى لا يلغي تغييرٌ واحد بقية التنسيقات.
        if let existing = styleRuns.last(where: { $0.range.intersection(range) != nil }) {
            run.isBold = existing.isBold
            run.isItalic = existing.isItalic
            run.isUnderlined = existing.isUnderlined
            run.isStrikethrough = existing.isStrikethrough
            run.colorHex = existing.colorHex
            run.fontName = existing.fontName
            run.fontSize = existing.fontSize
        }
        mutate(&run)
        styleRuns.append(run)
        restyle()
        onStyleRunsChange?(styleRuns)
    }

    func toggleBold() { mutateRuns { $0.isBold = !($0.isBold ?? false) } }
    func toggleItalic() { mutateRuns { $0.isItalic = !($0.isItalic ?? false) } }
    func toggleUnderline() { mutateRuns { $0.isUnderlined = !($0.isUnderlined ?? false) } }
    func toggleStrikethrough() { mutateRuns { $0.isStrikethrough = !($0.isStrikethrough ?? false) } }
    func applyTextColor(_ color: UIColor) { mutateRuns { $0.colorHex = color.hexString } }
    func applyFontName(_ name: String?) { mutateRuns { $0.fontName = name } }
    func applyFontSize(_ size: CGFloat) {
        mutateRuns { $0.fontSize = min(max(size, 8), 48) }
    }
    func adjustFontSize(by delta: CGFloat) {
        mutateRuns { run in
            let current = run.fontSize ?? baseFont.pointSize
            run.fontSize = min(max(current + delta, 8), 48)
        }
    }
    func clearFormatting() {
        let range = formattingRange
        guard range.length > 0 else { return }
        pushUndo(text)
        styleRuns.removeAll { $0.range.intersection(range) != nil }
        restyle()
        onStyleRunsChange?(styleRuns)
    }

    /// قائمة نقطية/مرقمة على أسطر التحديد (تبديل: إضافتها أو إزالتها).
    func toggleList(numbered: Bool) {
        let source = text as NSString
        guard source.length > 0 else { return }
        let paragraph = source.paragraphRange(for: formattingRange)
        let block = source.substring(with: paragraph)
        var lines = block.components(separatedBy: "\n")
        let bulletPrefix = "• "
        func numberPrefix(_ line: String) -> String? {
            let trimmed = line
            var digits = ""
            for character in trimmed {
                if character.isNumber { digits.append(character) } else { break }
            }
            guard !digits.isEmpty, trimmed.dropFirst(digits.count).hasPrefix(". ") else { return nil }
            return digits + ". "
        }
        let alreadyListed = lines.contains { $0.hasPrefix(bulletPrefix) || numberPrefix($0) != nil }
        if alreadyListed {
            lines = lines.map { line in
                if line.hasPrefix(bulletPrefix) { return String(line.dropFirst(bulletPrefix.count)) }
                if let prefix = numberPrefix(line) { return String(line.dropFirst(prefix.count)) }
                return line
            }
        } else {
            var number = 1
            lines = lines.map { line in
                guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return line }
                defer { number += 1 }
                return numbered ? "\(number). \(line)" : bulletPrefix + line
            }
        }
        let replacement = lines.joined(separator: "\n")
        pushUndo(text)
        redoStack.removeAll()
        styleRuns = TextStyleRun.adjusted(styleRuns, replacing: paragraph, withLength: (replacement as NSString).length)
        text = source.replacingCharacters(in: paragraph, with: replacement)
        selectedRange = NSRange(location: paragraph.location, length: (replacement as NSString).length)
        restyle()
        onTextChange?(text)
        onStyleRunsChange?(styleRuns)
    }

    /// إدراج جدول قابل للتحرير كنص منسّق عند المؤشر.
    func insertTable(rows: Int = 3, columns: Int = 3) {
        let cell = "        "
        let separator = "+" + Array(repeating: "--------", count: columns).joined(separator: "+") + "+"
        var lines: [String] = [separator]
        for _ in 0..<rows {
            lines.append("|" + Array(repeating: cell, count: columns).joined(separator: "|") + "|")
            lines.append(separator)
        }
        insertText("\n" + lines.joined(separator: "\n") + "\n")
    }
}

// ===== MathRenderer.swift =====

import UIKit
import CoreText

// MARK: - Result

/// نتيجة رسم معادلة: صورة سوداء شفافة الخلفية + صورة فارغة بنفس الحجم (تُستخدم داخل حقل الكتابة الشفاف).
final class MathRendered {
    let image: UIImage
    let placeholder: UIImage
    let size: CGSize
    /// المسافة تحت خط الأساس (لمحاذاة المعادلة مع النص).
    let descent: CGFloat

    init(image: UIImage, placeholder: UIImage, size: CGSize, descent: CGFloat) {
        self.image = image
        self.placeholder = placeholder
        self.size = size
        self.descent = descent
    }
}

enum MathRenderer {

    private static let cache: NSCache<NSString, MathRendered> = {
        let c = NSCache<NSString, MathRendered>()
        c.countLimit = 300
        return c
    }()

    static func render(latex: String, fontSize: CGFloat) -> MathRendered {
        let size: CGFloat = max(fontSize, 2)
        let key: NSString = "\(Int((size * 100).rounded()))|\(latex)" as NSString
        if let hit = cache.object(forKey: key) { return hit }

        let parser = MathParser(source: latex, fontSize: size)
        let box: MathBox = parser.parseAll()

        let pad: CGFloat = size * 0.06
        let width: CGFloat = min(max(ceil(box.width + pad * 2), 1), 4000)
        let height: CGFloat = min(max(ceil(box.ascent + box.descent + pad), 1), 2000)
        let baseline: CGFloat = box.ascent + pad / 2
        let canvas = CGSize(width: width, height: height)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 4
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        let image: UIImage = renderer.image { _ in
            box.paint(pad, baseline)
        }
        let placeholder: UIImage = renderer.image { _ in }

        let result = MathRendered(image: image, placeholder: placeholder, size: canvas, descent: max(height - baseline, 0))
        cache.setObject(result, forKey: key)
        return result
    }
}

// MARK: - Box

final class MathBox {
    var width: CGFloat
    var ascent: CGFloat
    var descent: CGFloat
    /// يرسم الصندوق: (x = بداية الصندوق، y = خط الأساس) بإحداثيات UIKit (y للأسفل).
    var paint: (CGFloat, CGFloat) -> Void

    init(width: CGFloat, ascent: CGFloat, descent: CGFloat, paint: @escaping (CGFloat, CGFloat) -> Void) {
        self.width = width
        self.ascent = ascent
        self.descent = descent
        self.paint = paint
    }

    static func empty(_ width: CGFloat = 0) -> MathBox {
        MathBox(width: width, ascent: 0, descent: 0, paint: { _, _ in })
    }
}

private struct MathStyle {
    var size: CGFloat
    var bold: Bool = false
    var roman: Bool = false

    var scripted: MathStyle {
        var copy = self
        copy.size = max(size * 0.7, 4)
        return copy
    }
}

private enum ItemKind { case ord, bin, rel, open, close, punct }

private struct Item {
    var box: MathBox
    var kind: ItemKind
    var limits: Bool = false
}

// MARK: - Parser + layout

final class MathParser {

    private let chars: [Character]
    private var pos: Int = 0
    private let baseSize: CGFloat

    init(source: String, fontSize: CGFloat) {
        chars = Array(source.replacingOccurrences(of: "\u{00A0}", with: " "))
        baseSize = fontSize
    }

    func parseAll() -> MathBox {
        let style = MathStyle(size: baseSize)
        return parseSequence(style, stopAt: nil, stopAtRight: false)
    }

    // MARK: Tables

    private static let greekItalic: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε",
        "zeta": "ζ", "eta": "η", "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "varpi": "ϖ", "rho": "ρ",
        "varrho": "ϱ", "sigma": "σ", "varsigma": "ς", "tau": "τ", "upsilon": "υ", "phi": "φ",
        "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω"
    ]

    private static let ordSymbols: [String: String] = [
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ",
        "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "infty": "∞", "partial": "∂", "nabla": "∇", "hbar": "ℏ", "ell": "ℓ", "degree": "°",
        "prime": "′", "angle": "∠", "triangle": "△", "forall": "∀", "exists": "∃", "neg": "¬",
        "emptyset": "∅", "Re": "ℜ", "Im": "ℑ", "ldots": "…", "dots": "…", "cdots": "⋯", "vdots": "⋮",
        "ddots": "⋱", "therefore": "∴", "because": "∵", "aleph": "ℵ", "surd": "√", "top": "⊤", "bot": "⊥",
        "%": "%", "$": "$", "#": "#", "&": "&", "_": "_", "{": "{", "}": "}", "|": "‖", "lbrace": "{", "rbrace": "}",
        "langle": "⟨", "rangle": "⟩"
    ]

    private static let binSymbols: [String: String] = [
        "times": "×", "cdot": "·", "div": "÷", "pm": "±", "mp": "∓", "ast": "∗", "star": "⋆",
        "circ": "∘", "bullet": "•", "cup": "∪", "cap": "∩", "oplus": "⊕", "otimes": "⊗",
        "wedge": "∧", "vee": "∨", "setminus": "∖"
    ]

    private static let relSymbols: [String: String] = [
        "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥", "ne": "≠", "neq": "≠", "approx": "≈",
        "equiv": "≡", "sim": "∼", "simeq": "≃", "cong": "≅", "propto": "∝", "ll": "≪", "gg": "≫",
        "in": "∈", "notin": "∉", "ni": "∋", "subset": "⊂", "supset": "⊃", "subseteq": "⊆",
        "supseteq": "⊇", "to": "→", "rightarrow": "→", "leftarrow": "←", "leftrightarrow": "↔",
        "Rightarrow": "⇒", "Leftarrow": "⇐", "Leftrightarrow": "⇔", "implies": "⇒", "iff": "⇔",
        "mapsto": "↦", "uparrow": "↑", "downarrow": "↓", "perp": "⊥", "parallel": "∥"
    ]

    private static let functionNames: Set<String> = [
        "sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh",
        "log", "ln", "exp", "det", "dim", "ker", "gcd", "lim", "max", "min", "sup", "inf", "deg", "arg"
    ]

    private static let limitFunctions: Set<String> = ["lim", "max", "min", "sup", "inf"]

    // MARK: Fonts + text boxes

    private func font(_ size: CGFloat, italic: Bool, bold: Bool) -> UIFont {
        let name: String
        if bold && italic { name = "TimesNewRomanPS-BoldItalicMT" }
        else if bold { name = "TimesNewRomanPS-BoldMT" }
        else if italic { name = "TimesNewRomanPS-ItalicMT" }
        else { name = "TimesNewRomanPSMT" }
        return UIFont(name: name, size: size) ?? UIFont.systemFont(ofSize: size)
    }

    private func textBox(_ string: String, size: CGFloat, italic: Bool, bold: Bool) -> MathBox {
        let uiFont: UIFont = font(size, italic: italic, bold: bold)
        let attributed = NSAttributedString(string: string, attributes: [.font: uiFont])
        let line: CTLine = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let advance: CGFloat = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let bounds: CGRect = CTLineGetBoundsWithOptions(line, CTLineBoundsOptions.useGlyphPathBounds)
        let isBlank: Bool = string.trimmingCharacters(in: .whitespaces).isEmpty
        let up: CGFloat = isBlank ? 0 : max(bounds.maxY, 0)
        let down: CGFloat = isBlank ? 0 : max(-bounds.minY, 0)
        return MathBox(width: advance, ascent: up, descent: down, paint: { x, y in
            guard let context = UIGraphicsGetCurrentContext() else { return }
            context.saveGState()
            context.setFillColor(UIColor.black.cgColor)
            context.textMatrix = CGAffineTransform.identity
            context.translateBy(x: x, y: y)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = CGPoint.zero
            CTLineDraw(line, context)
            context.restoreGState()
        })
    }

    private func symbolBox(_ string: String, _ style: MathStyle, italic: Bool = false) -> MathBox {
        textBox(string, size: style.size, italic: italic, bold: style.bold)
    }

    // MARK: Sequence

    private func lookingAt(_ word: String) -> Bool {
        let target: [Character] = Array(word)
        guard pos + target.count <= chars.count else { return false }
        for index in 0..<target.count {
            if chars[pos + index] != target[index] { return false }
        }
        return true
    }

    private func atRightDelimiter() -> Bool {
        guard lookingAt("\\right") else { return false }
        let after: Int = pos + 6
        return after >= chars.count || !chars[after].isLetter
    }

    private func skipSpaces() {
        while pos < chars.count, chars[pos] == " " || chars[pos] == "\n" || chars[pos] == "\t" { pos += 1 }
    }

    private func parseSequence(_ style: MathStyle, stopAt close: Character?, stopAtRight: Bool) -> MathBox {
        var items: [Item] = []
        var safety: Int = 0
        while pos < chars.count && safety < 20000 {
            safety += 1
            let c: Character = chars[pos]
            if let close = close, c == close { break }
            if stopAtRight && atRightDelimiter() { break }
            if c == "}" { pos += 1; continue }
            let before: Int = pos
            var item: Item = parseAtom(style, previous: items.last?.kind)
            item = parseScripts(item, style)
            items.append(item)
            if pos == before { pos += 1 }
        }
        return assemble(items, style)
    }

    private func assemble(_ items: [Item], _ style: MathStyle) -> MathBox {
        let fs: CGFloat = style.size
        var x: CGFloat = 0
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var placements: [(MathBox, CGFloat)] = []
        for (index, item) in items.enumerated() {
            var before: CGFloat = 0
            var after: CGFloat = 0
            switch item.kind {
            case .bin: before = 0.22 * fs; after = 0.22 * fs
            case .rel: before = 0.28 * fs; after = 0.28 * fs
            case .punct: after = 0.17 * fs
            default: break
            }
            if index == 0 { before = 0 }
            if index == items.count - 1 { after = 0 }
            x += before
            placements.append((item.box, x))
            x += item.box.width + after
            ascent = max(ascent, item.box.ascent)
            descent = max(descent, item.box.descent)
        }
        let total: CGFloat = x
        return MathBox(width: total, ascent: ascent, descent: descent, paint: { originX, originY in
            for (box, dx) in placements { box.paint(originX + dx, originY) }
        })
    }

    // MARK: Atoms

    private func parseArgument(_ style: MathStyle) -> MathBox {
        skipSpaces()
        guard pos < chars.count else { return MathBox.empty() }
        if chars[pos] == "{" {
            pos += 1
            let box: MathBox = parseSequence(style, stopAt: "}", stopAtRight: false)
            if pos < chars.count, chars[pos] == "}" { pos += 1 }
            return box
        }
        let before: Int = pos
        let item: Item = parseAtom(style, previous: nil)
        if pos == before { pos += 1 }
        return item.box
    }

    private func readRawGroup() -> String {
        skipSpaces()
        guard pos < chars.count else { return "" }
        if chars[pos] != "{" {
            let single: String = String(chars[pos])
            pos += 1
            return single
        }
        pos += 1
        var depth: Int = 1
        var result: String = ""
        while pos < chars.count {
            let c: Character = chars[pos]
            pos += 1
            if c == "{" { depth += 1 }
            if c == "}" {
                depth -= 1
                if depth == 0 { break }
            }
            result.append(c)
        }
        return result
    }

    private func isUnaryContext(_ previous: ItemKind?) -> Bool {
        guard let previous = previous else { return true }
        switch previous {
        case .bin, .rel, .open, .punct: return true
        default: return false
        }
    }

    private func parseAtom(_ style: MathStyle, previous: ItemKind?) -> Item {
        guard pos < chars.count else { return Item(box: MathBox.empty(), kind: .ord) }
        let c: Character = chars[pos]
        switch c {
        case "{":
            pos += 1
            let box: MathBox = parseSequence(style, stopAt: "}", stopAtRight: false)
            if pos < chars.count, chars[pos] == "}" { pos += 1 }
            return Item(box: box, kind: .ord)
        case "\\":
            return parseCommand(style, previous: previous)
        case " ", "\n", "\t":
            pos += 1
            return Item(box: MathBox.empty(), kind: .ord)
        case "^", "_":
            return Item(box: MathBox.empty(), kind: .ord)
        case "~":
            pos += 1
            return Item(box: MathBox.empty(0.25 * style.size), kind: .ord)
        case "&":
            pos += 1
            return Item(box: MathBox.empty(0.5 * style.size), kind: .ord)
        case "+":
            pos += 1
            return Item(box: symbolBox("+", style), kind: isUnaryContext(previous) ? .ord : .bin)
        case "-":
            pos += 1
            return Item(box: symbolBox("\u{2212}", style), kind: isUnaryContext(previous) ? .ord : .bin)
        case "*":
            pos += 1
            return Item(box: symbolBox("\u{2217}", style), kind: .bin)
        case "=", "<", ">":
            pos += 1
            return Item(box: symbolBox(String(c), style), kind: .rel)
        case "(", "[":
            pos += 1
            return Item(box: symbolBox(String(c), style), kind: .open)
        case ")", "]":
            pos += 1
            return Item(box: symbolBox(String(c), style), kind: .close)
        case ",", ";":
            pos += 1
            return Item(box: symbolBox(String(c), style), kind: .punct)
        case "'":
            pos += 1
            return Item(box: symbolBox("\u{2032}", style), kind: .ord)
        default:
            pos += 1
            let text: String = String(c)
            let isLatinLetter: Bool = c.isASCII && c.isLetter
            let italic: Bool = isLatinLetter && !style.roman
            return Item(box: symbolBox(text, style, italic: italic), kind: .ord)
        }
    }

    // MARK: Scripts

    private func parseScripts(_ item: Item, _ style: MathStyle) -> Item {
        var sub: MathBox? = nil
        var sup: MathBox? = nil
        var safety: Int = 0
        while pos < chars.count && safety < 8 {
            safety += 1
            let c: Character = chars[pos]
            if c == "^" {
                pos += 1
                sup = parseArgument(style.scripted)
            } else if c == "_" {
                pos += 1
                sub = parseArgument(style.scripted)
            } else {
                break
            }
        }
        if sub == nil && sup == nil { return item }
        var result = item
        if item.limits {
            result.box = attachLimits(base: item.box, sub: sub, sup: sup, style: style)
        } else {
            result.box = attachScripts(base: item.box, sub: sub, sup: sup, style: style)
        }
        result.limits = false
        return result
    }

    private func attachScripts(base: MathBox, sub: MathBox?, sup: MathBox?, style: MathStyle) -> MathBox {
        let fs: CGFloat = style.size
        var supShift: CGFloat = 0
        var subShift: CGFloat = 0
        if let sup = sup {
            supShift = max(0.38 * fs, base.ascent - 0.45 * fs)
            supShift = max(supShift, sup.descent + 0.2 * fs)
        }
        if let sub = sub {
            subShift = max(0.2 * fs, base.descent + 0.1 * fs)
            subShift = max(subShift, sub.ascent - 0.5 * fs)
        }
        if let sup = sup, let sub = sub {
            let gap: CGFloat = (supShift - sup.descent) - (sub.ascent - subShift)
            if gap < 0.15 * fs { subShift += 0.15 * fs - gap }
        }
        let scriptWidth: CGFloat = max(sup?.width ?? 0, sub?.width ?? 0)
        let ascent: CGFloat = max(base.ascent, supShift + (sup?.ascent ?? 0))
        let descent: CGFloat = max(base.descent, subShift + (sub?.descent ?? 0))
        let pad: CGFloat = 0.04 * fs
        let baseWidth: CGFloat = base.width
        return MathBox(width: baseWidth + scriptWidth + pad, ascent: ascent, descent: descent, paint: { x, y in
            base.paint(x, y)
            if let sup = sup { sup.paint(x + baseWidth + pad / 2, y - supShift) }
            if let sub = sub { sub.paint(x + baseWidth + pad / 2, y + subShift) }
        })
    }

    private func attachLimits(base: MathBox, sub: MathBox?, sup: MathBox?, style: MathStyle) -> MathBox {
        let fs: CGFloat = style.size
        let gap: CGFloat = 0.12 * fs
        let width: CGFloat = max(base.width, max(sub?.width ?? 0, sup?.width ?? 0))
        var ascent: CGFloat = base.ascent
        var descent: CGFloat = base.descent
        if let sup = sup { ascent += gap + sup.descent + sup.ascent }
        if let sub = sub { descent += gap + sub.ascent + sub.descent }
        let baseAscent: CGFloat = base.ascent
        let baseDescent: CGFloat = base.descent
        return MathBox(width: width, ascent: ascent, descent: descent, paint: { x, y in
            base.paint(x + (width - base.width) / 2, y)
            if let sup = sup { sup.paint(x + (width - sup.width) / 2, y - baseAscent - gap - sup.descent) }
            if let sub = sub { sub.paint(x + (width - sub.width) / 2, y + baseDescent + gap + sub.ascent) }
        })
    }

    // MARK: Commands

    private func parseCommand(_ style: MathStyle, previous: ItemKind?) -> Item {
        pos += 1
        guard pos < chars.count else { return Item(box: MathBox.empty(), kind: .ord) }
        var name: String = ""
        if chars[pos].isASCII && chars[pos].isLetter {
            while pos < chars.count, chars[pos].isASCII, chars[pos].isLetter {
                name.append(chars[pos])
                pos += 1
            }
        } else {
            name = String(chars[pos])
            pos += 1
        }
        let fs: CGFloat = style.size

        switch name {
        case "frac", "dfrac", "tfrac":
            let numerator: MathBox = parseArgument(style)
            let denominator: MathBox = parseArgument(style)
            return Item(box: fractionBox(numerator, denominator, style), kind: .ord)

        case "sqrt":
            var index: MathBox? = nil
            skipSpaces()
            if pos < chars.count, chars[pos] == "[" {
                pos += 1
                index = parseSequence(style.scripted, stopAt: "]", stopAtRight: false)
                if pos < chars.count, chars[pos] == "]" { pos += 1 }
            }
            let radicand: MathBox = parseArgument(style)
            return Item(box: radicalBox(radicand, index: index, style), kind: .ord)

        case "left":
            let opening: String = readDelimiter()
            let inner: MathBox = parseSequence(style, stopAt: nil, stopAtRight: true)
            var closing: String = "."
            if atRightDelimiter() {
                pos += 6
                closing = readDelimiter()
            }
            return Item(box: delimited(opening, inner, closing, style), kind: .ord)

        case "right":
            _ = readDelimiter()
            return Item(box: MathBox.empty(), kind: .ord)

        case "text", "textrm", "mbox", "operatorname", "mathrm", "textit":
            let raw: String = readRawGroup()
            let italic: Bool = name == "textit"
            return Item(box: textBox(raw, size: fs, italic: italic, bold: style.bold), kind: .ord)

        case "mathbf", "textbf", "boldsymbol", "bm":
            var bold = style
            bold.bold = true
            return Item(box: parseArgument(bold), kind: .ord)

        case "mathit":
            return Item(box: parseArgument(style), kind: .ord)

        case "vec", "hat", "bar", "overline", "underline", "dot", "ddot", "tilde", "widehat", "overrightarrow", "widetilde":
            let argument: MathBox = parseArgument(style)
            return Item(box: accentBox(name, argument, style), kind: .ord)

        case "sum", "prod":
            let glyph: String = name == "sum" ? "∑" : "∏"
            let big: MathBox = centeredOnAxis(textBox(glyph, size: fs * 1.35, italic: false, bold: false), style)
            return Item(box: big, kind: .ord, limits: true)

        case "int", "oint", "iint", "iiint":
            let glyph: String = name == "oint" ? "∮" : (name == "iint" ? "∬" : (name == "iiint" ? "∭" : "∫"))
            let big: MathBox = centeredOnAxis(textBox(glyph, size: fs * 1.6, italic: false, bold: false), style)
            return Item(box: big, kind: .ord)

        case ",":
            return Item(box: MathBox.empty(0.17 * fs), kind: .ord)
        case ":", ">":
            return Item(box: MathBox.empty(0.22 * fs), kind: .ord)
        case ";":
            return Item(box: MathBox.empty(0.28 * fs), kind: .ord)
        case "!":
            return Item(box: MathBox.empty(), kind: .ord)
        case " ":
            return Item(box: MathBox.empty(0.25 * fs), kind: .ord)
        case "quad":
            return Item(box: MathBox.empty(fs), kind: .ord)
        case "qquad":
            return Item(box: MathBox.empty(2 * fs), kind: .ord)
        case "\\":
            return Item(box: MathBox.empty(fs), kind: .ord)

        case "displaystyle", "textstyle", "scriptstyle", "limits", "nolimits", "big", "Big", "bigg", "Bigg":
            return Item(box: MathBox.empty(), kind: .ord)

        case "begin", "end":
            _ = readRawGroup()
            return Item(box: MathBox.empty(), kind: .ord)

        default:
            break
        }

        if let greek = MathParser.greekItalic[name] {
            return Item(box: symbolBox(greek, style, italic: !style.roman), kind: .ord)
        }
        if let symbol = MathParser.binSymbols[name] {
            return Item(box: symbolBox(symbol, style), kind: .bin)
        }
        if let symbol = MathParser.relSymbols[name] {
            return Item(box: symbolBox(symbol, style), kind: .rel)
        }
        if let symbol = MathParser.ordSymbols[name] {
            return Item(box: symbolBox(symbol, style), kind: .ord)
        }
        if MathParser.functionNames.contains(name) {
            let word: MathBox = textBox(name, size: fs, italic: false, bold: false)
            let spaced = MathBox(width: word.width + 0.14 * fs, ascent: word.ascent, descent: word.descent, paint: word.paint)
            return Item(box: spaced, kind: .ord, limits: MathParser.limitFunctions.contains(name))
        }
        return Item(box: textBox(name, size: fs, italic: false, bold: false), kind: .ord)
    }

    // MARK: Delimiters

    private func readDelimiter() -> String {
        skipSpaces()
        guard pos < chars.count else { return "." }
        let c: Character = chars[pos]
        if c == "\\" {
            pos += 1
            guard pos < chars.count else { return "." }
            if chars[pos].isASCII && chars[pos].isLetter {
                var name: String = ""
                while pos < chars.count, chars[pos].isASCII, chars[pos].isLetter {
                    name.append(chars[pos])
                    pos += 1
                }
                switch name {
                case "langle": return "⟨"
                case "rangle": return "⟩"
                case "lbrace": return "{"
                case "rbrace": return "}"
                case "vert", "lvert", "rvert": return "|"
                case "Vert", "lVert", "rVert": return "‖"
                case "lfloor": return "⌊"
                case "rfloor": return "⌋"
                case "lceil": return "⌈"
                case "rceil": return "⌉"
                default: return "."
                }
            }
            let escaped: String = String(chars[pos])
            pos += 1
            return escaped == "|" ? "‖" : escaped
        }
        pos += 1
        return String(c)
    }

    private func delimited(_ opening: String, _ inner: MathBox, _ closing: String, _ style: MathStyle) -> MathBox {
        let left: MathBox = delimiterBox(opening, content: inner, style: style)
        let right: MathBox = delimiterBox(closing, content: inner, style: style)
        let ascent: CGFloat = max(inner.ascent, max(left.ascent, right.ascent))
        let descent: CGFloat = max(inner.descent, max(left.descent, right.descent))
        let width: CGFloat = left.width + inner.width + right.width
        return MathBox(width: width, ascent: ascent, descent: descent, paint: { x, y in
            left.paint(x, y)
            inner.paint(x + left.width, y)
            right.paint(x + left.width + inner.width, y)
        })
    }

    private func delimiterBox(_ symbol: String, content: MathBox, style: MathStyle) -> MathBox {
        if symbol == "." || symbol.isEmpty { return MathBox.empty() }
        let fs: CGFloat = style.size
        let totalHeight: CGFloat = content.ascent + content.descent
        if totalHeight <= fs * 1.25 {
            return textBox(symbol, size: fs, italic: false, bold: false)
        }
        let top: CGFloat = content.ascent + 0.08 * fs
        let bottom: CGFloat = content.descent + 0.08 * fs
        let w: CGFloat
        switch symbol {
        case "(", ")": w = 0.3 * fs
        case "[", "]": w = 0.28 * fs
        case "{", "}": w = 0.36 * fs
        case "|": w = 0.14 * fs
        case "‖": w = 0.26 * fs
        default: w = 0.3 * fs
        }
        let pad: CGFloat = 0.05 * fs
        let lineWidth: CGFloat = max(fs * 0.05, 0.6)
        return MathBox(width: w + pad * 2, ascent: top, descent: bottom, paint: { x, y in
            guard let context = UIGraphicsGetCurrentContext() else { return }
            let yTop: CGFloat = y - top
            let yBottom: CGFloat = y + bottom
            let yMid: CGFloat = (yTop + yBottom) / 2
            let x0: CGFloat = x + pad
            let x1: CGFloat = x0 + w
            let xm: CGFloat = (x0 + x1) / 2
            context.saveGState()
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(lineWidth)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            switch symbol {
            case "(":
                context.move(to: CGPoint(x: x1, y: yTop))
                context.addQuadCurve(to: CGPoint(x: x1, y: yBottom), control: CGPoint(x: 2 * x0 - x1, y: yMid))
            case ")":
                context.move(to: CGPoint(x: x0, y: yTop))
                context.addQuadCurve(to: CGPoint(x: x0, y: yBottom), control: CGPoint(x: 2 * x1 - x0, y: yMid))
            case "[":
                context.move(to: CGPoint(x: x1, y: yTop))
                context.addLine(to: CGPoint(x: x0, y: yTop))
                context.addLine(to: CGPoint(x: x0, y: yBottom))
                context.addLine(to: CGPoint(x: x1, y: yBottom))
            case "]":
                context.move(to: CGPoint(x: x0, y: yTop))
                context.addLine(to: CGPoint(x: x1, y: yTop))
                context.addLine(to: CGPoint(x: x1, y: yBottom))
                context.addLine(to: CGPoint(x: x0, y: yBottom))
            case "{", "}":
                let startX: CGFloat = symbol == "{" ? x1 : x0
                let tipX: CGFloat = symbol == "{" ? x0 : x1
                let q: CGFloat = min(0.25 * fs, (yBottom - yTop) / 4)
                context.move(to: CGPoint(x: startX, y: yTop))
                context.addQuadCurve(to: CGPoint(x: xm, y: yTop + q), control: CGPoint(x: xm, y: yTop))
                context.addLine(to: CGPoint(x: xm, y: yMid - q))
                context.addQuadCurve(to: CGPoint(x: tipX, y: yMid), control: CGPoint(x: xm, y: yMid))
                context.addQuadCurve(to: CGPoint(x: xm, y: yMid + q), control: CGPoint(x: xm, y: yMid))
                context.addLine(to: CGPoint(x: xm, y: yBottom - q))
                context.addQuadCurve(to: CGPoint(x: startX, y: yBottom), control: CGPoint(x: xm, y: yBottom))
            case "|":
                context.move(to: CGPoint(x: xm, y: yTop))
                context.addLine(to: CGPoint(x: xm, y: yBottom))
            case "‖":
                context.move(to: CGPoint(x: xm - w * 0.25, y: yTop))
                context.addLine(to: CGPoint(x: xm - w * 0.25, y: yBottom))
                context.move(to: CGPoint(x: xm + w * 0.25, y: yTop))
                context.addLine(to: CGPoint(x: xm + w * 0.25, y: yBottom))
            case "⟨":
                context.move(to: CGPoint(x: x1, y: yTop))
                context.addLine(to: CGPoint(x: x0, y: yMid))
                context.addLine(to: CGPoint(x: x1, y: yBottom))
            case "⟩":
                context.move(to: CGPoint(x: x0, y: yTop))
                context.addLine(to: CGPoint(x: x1, y: yMid))
                context.addLine(to: CGPoint(x: x0, y: yBottom))
            case "⌊":
                context.move(to: CGPoint(x: x0, y: yTop))
                context.addLine(to: CGPoint(x: x0, y: yBottom))
                context.addLine(to: CGPoint(x: x1, y: yBottom))
            case "⌋":
                context.move(to: CGPoint(x: x1, y: yTop))
                context.addLine(to: CGPoint(x: x1, y: yBottom))
                context.addLine(to: CGPoint(x: x0, y: yBottom))
            case "⌈":
                context.move(to: CGPoint(x: x1, y: yTop))
                context.addLine(to: CGPoint(x: x0, y: yTop))
                context.addLine(to: CGPoint(x: x0, y: yBottom))
            case "⌉":
                context.move(to: CGPoint(x: x0, y: yTop))
                context.addLine(to: CGPoint(x: x1, y: yTop))
                context.addLine(to: CGPoint(x: x1, y: yBottom))
            default:
                break
            }
            context.strokePath()
            context.restoreGState()
        })
    }

    // MARK: Fraction / radical / accents

    private func fractionBox(_ numerator: MathBox, _ denominator: MathBox, _ style: MathStyle) -> MathBox {
        let fs: CGFloat = style.size
        let axis: CGFloat = 0.25 * fs
        let thickness: CGFloat = max(fs * 0.045, 0.5)
        let gap: CGFloat = 0.1 * fs
        let padX: CGFloat = 0.1 * fs
        let denominatorAscent: CGFloat = max(denominator.ascent, 0.45 * fs)
        let numeratorBase: CGFloat = axis + thickness / 2 + gap + numerator.descent
        let denominatorDepth: CGFloat = denominatorAscent + gap + thickness / 2 - axis
        let width: CGFloat = max(numerator.width, denominator.width) + 2 * padX
        let ascent: CGFloat = numeratorBase + numerator.ascent
        let descent: CGFloat = denominatorDepth + denominator.descent
        return MathBox(width: width, ascent: ascent, descent: descent, paint: { x, y in
            numerator.paint(x + (width - numerator.width) / 2, y - numeratorBase)
            denominator.paint(x + (width - denominator.width) / 2, y + denominatorDepth)
            guard let context = UIGraphicsGetCurrentContext() else { return }
            context.saveGState()
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(thickness)
            context.move(to: CGPoint(x: x + padX / 2, y: y - axis))
            context.addLine(to: CGPoint(x: x + width - padX / 2, y: y - axis))
            context.strokePath()
            context.restoreGState()
        })
    }

    private func radicalBox(_ radicand: MathBox, index: MathBox?, _ style: MathStyle) -> MathBox {
        let fs: CGFloat = style.size
        let thickness: CGFloat = max(fs * 0.05, 0.6)
        let signWidth: CGFloat = 0.5 * fs
        let topGap: CGFloat = 0.14 * fs
        let top: CGFloat = max(radicand.ascent, 0.5 * fs) + topGap
        let bottom: CGFloat = radicand.descent
        let indexWidth: CGFloat = index.map { max($0.width - 0.15 * fs, 0) } ?? 0
        let width: CGFloat = indexWidth + signWidth + radicand.width + 0.12 * fs
        let ascent: CGFloat = top + thickness
        return MathBox(width: width, ascent: ascent, descent: bottom, paint: { x, y in
            guard let context = UIGraphicsGetCurrentContext() else { return }
            let x0: CGFloat = x + indexWidth
            let yTop: CGFloat = y - top
            let yBottom: CGFloat = y + bottom
            let yMid: CGFloat = yTop + 0.6 * (yBottom - yTop)
            context.saveGState()
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(thickness)
            context.setLineJoin(.miter)
            context.move(to: CGPoint(x: x0, y: yMid))
            context.addLine(to: CGPoint(x: x0 + 0.15 * fs, y: yMid - 0.05 * fs))
            context.addLine(to: CGPoint(x: x0 + 0.3 * fs, y: yBottom))
            context.addLine(to: CGPoint(x: x0 + signWidth, y: yTop))
            context.addLine(to: CGPoint(x: x0 + signWidth + radicand.width + 0.1 * fs, y: yTop))
            context.strokePath()
            context.restoreGState()
            radicand.paint(x0 + signWidth + 0.04 * fs, y)
            if let index = index { index.paint(x, y - top * 0.55) }
        })
    }

    private func centeredOnAxis(_ box: MathBox, _ style: MathStyle) -> MathBox {
        let axis: CGFloat = 0.25 * style.size
        let center: CGFloat = (box.ascent - box.descent) / 2
        let shift: CGFloat = center - axis
        return MathBox(width: box.width, ascent: box.ascent - shift, descent: box.descent + shift, paint: { x, y in
            box.paint(x, y + shift)
        })
    }

    private func accentBox(_ kind: String, _ argument: MathBox, _ style: MathStyle) -> MathBox {
        let fs: CGFloat = style.size
        let gap: CGFloat = 0.1 * fs
        let thickness: CGFloat = max(fs * 0.045, 0.5)
        let width: CGFloat = argument.width
        switch kind {
        case "underline":
            let depth: CGFloat = argument.descent + gap
            return MathBox(width: width, ascent: argument.ascent, descent: depth + thickness, paint: { x, y in
                argument.paint(x, y)
                guard let context = UIGraphicsGetCurrentContext() else { return }
                context.saveGState()
                context.setStrokeColor(UIColor.black.cgColor)
                context.setLineWidth(thickness)
                context.move(to: CGPoint(x: x, y: y + depth))
                context.addLine(to: CGPoint(x: x + width, y: y + depth))
                context.strokePath()
                context.restoreGState()
            })
        default:
            let rise: CGFloat = max(argument.ascent, 0.45 * fs) + gap
            let extra: CGFloat = (kind == "ddot" || kind == "dot") ? 0.08 * fs : 0.12 * fs
            return MathBox(width: width, ascent: rise + extra, descent: argument.descent, paint: { x, y in
                argument.paint(x, y)
                guard let context = UIGraphicsGetCurrentContext() else { return }
                let yLine: CGFloat = y - rise
                let cx: CGFloat = x + width / 2 + (width < fs ? 0.05 * fs : 0)
                context.saveGState()
                context.setStrokeColor(UIColor.black.cgColor)
                context.setFillColor(UIColor.black.cgColor)
                context.setLineWidth(thickness)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                switch kind {
                case "overline", "bar":
                    context.move(to: CGPoint(x: x, y: yLine))
                    context.addLine(to: CGPoint(x: x + width, y: yLine))
                    context.strokePath()
                case "vec", "overrightarrow":
                    let head: CGFloat = 0.12 * fs
                    context.move(to: CGPoint(x: x, y: yLine))
                    context.addLine(to: CGPoint(x: x + width, y: yLine))
                    context.move(to: CGPoint(x: x + width - head, y: yLine - head * 0.7))
                    context.addLine(to: CGPoint(x: x + width, y: yLine))
                    context.addLine(to: CGPoint(x: x + width - head, y: yLine + head * 0.7))
                    context.strokePath()
                case "hat", "widehat":
                    let half: CGFloat = max(min(width / 2, 0.3 * fs), 0.12 * fs)
                    context.move(to: CGPoint(x: cx - half, y: yLine + 0.08 * fs))
                    context.addLine(to: CGPoint(x: cx, y: yLine - 0.04 * fs))
                    context.addLine(to: CGPoint(x: cx + half, y: yLine + 0.08 * fs))
                    context.strokePath()
                case "tilde", "widetilde":
                    let half: CGFloat = max(min(width / 2, 0.3 * fs), 0.14 * fs)
                    context.move(to: CGPoint(x: cx - half, y: yLine + 0.04 * fs))
                    context.addQuadCurve(to: CGPoint(x: cx, y: yLine + 0.02 * fs), control: CGPoint(x: cx - half / 2, y: yLine - 0.08 * fs))
                    context.addQuadCurve(to: CGPoint(x: cx + half, y: yLine - 0.02 * fs), control: CGPoint(x: cx + half / 2, y: yLine + 0.12 * fs))
                    context.strokePath()
                case "dot":
                    let r: CGFloat = 0.045 * fs
                    context.fillEllipse(in: CGRect(x: cx - r, y: yLine - r, width: 2 * r, height: 2 * r))
                case "ddot":
                    let r: CGFloat = 0.045 * fs
                    context.fillEllipse(in: CGRect(x: cx - 0.1 * fs - r, y: yLine - r, width: 2 * r, height: 2 * r))
                    context.fillEllipse(in: CGRect(x: cx + 0.1 * fs - r, y: yLine - r, width: 2 * r, height: 2 * r))
                default:
                    break
                }
                context.restoreGState()
            })
        }
    }
}

// ===== TextFlow.swift =====

import UIKit

enum TextFlow {

    /// مقدار إنزال النص (كنسبة من حجم الخط) ليجلس على السطر كالكتابة اليدوية. زد الرقم لإنزال أكثر وقلّله لإنزال أقل.
    static let baselineDropRatio: CGFloat = 0.25

    /// رفع الكتابة للأعلى كنسبة (2%) من ارتفاع السطر. بما أن ارتفاع السطر = حجم الخط × التباعد فالنسبة تبقى ثابتة مهما غيّرت تباعد الأسطر.
    static let baselineRaiseRatio: CGFloat = 0

    /// الإزاحة الكاملة للأسفل: وزن الـ descender + الإنزال الإضافي. تُستخدم في الرسم وفي حقل الكتابة ليتطابقا.
    static func baselineShift(font: UIFont, spacing: CGFloat) -> CGFloat {
        let scaled: UIFont = font.withSize(font.pointSize * spacing / 1.5)
        let lineHeight: CGFloat = font.pointSize * spacing
        return -scaled.descender + scaled.pointSize * baselineDropRatio - lineHeight * baselineRaiseRatio
    }

    // MARK: - Equations (inline)

    /// المعادلة تُخزَّن داخل النص كالتالي: U+FFFC + كود LaTeX + U+E001 (الفراغات تُستبدل بـ NBSP لئلا ينكسر السطر داخلها).
    static let equationStartUnit: unichar = 0xFFFC
    static let equationEndUnit: unichar = 0xE001

    static func equationToken(_ latex: String) -> String {
        var cleaned: String = latex
        cleaned = cleaned.replacingOccurrences(of: "\u{FFFC}", with: "")
        cleaned = cleaned.replacingOccurrences(of: "\u{E001}", with: "")
        cleaned = cleaned.replacingOccurrences(of: "\n", with: " ")
        cleaned = cleaned.replacingOccurrences(of: "\r", with: " ")
        cleaned = cleaned.replacingOccurrences(of: " ", with: "\u{00A0}")
        return "\u{FFFC}" + cleaned + "\u{E001}"
    }

    static func equationRanges(in source: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        let length: Int = source.length
        var index: Int = 0
        while index < length {
            if source.character(at: index) == equationStartUnit {
                var end: Int = index + 1
                while end < length && source.character(at: end) != equationEndUnit && source.character(at: end) != equationStartUnit { end += 1 }
                if end < length && source.character(at: end) == equationEndUnit {
                    ranges.append(NSRange(location: index, length: end - index + 1))
                    index = end + 1
                    continue
                }
            }
            index += 1
        }
        return ranges
    }

    static func latex(in source: NSString, range: NSRange) -> String {
        guard range.length >= 2 else { return "" }
        let inner: NSRange = NSRange(location: range.location + 1, length: range.length - 2)
        return source.substring(with: inner).replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// يحوّل رموز المعادلات في النص المنسَّق إلى صور (مرفقات). الحقل الشفاف يحجز المكان فقط ولا يرسم شيئاً.
    private static func applyEquations(to result: NSMutableAttributedString, source: NSString, font: UIFont, color: UIColor) {
        let ranges: [NSRange] = equationRanges(in: source)
        if ranges.isEmpty { return }
        let visible: Bool = color.cgColor.alpha > 0.01
        let size: CGFloat = font.pointSize
        let hidden: UIFont = UIFont.systemFont(ofSize: 0.01)
        for range in ranges {
            if range.length > 1 {
                let tail = NSRange(location: range.location + 1, length: range.length - 1)
                result.addAttributes([.font: hidden, .foregroundColor: UIColor.clear], range: tail)
            }
            let rendered: MathRendered = MathRenderer.render(latex: latex(in: source, range: range), fontSize: size)
            let attachment = NSTextAttachment()
            attachment.image = visible ? rendered.image : rendered.placeholder
            attachment.bounds = CGRect(x: 0, y: -rendered.descent, width: rendered.size.width, height: rendered.size.height)
            result.addAttribute(.attachment, value: attachment, range: NSRange(location: range.location, length: 1))
        }
    }

    static func attributes(_ line: String, font: UIFont, spacing: CGFloat, color: UIColor, arabic: Bool) -> [NSAttributedString.Key: Any] {
        let letter = line.unicodeScalars.first { $0.properties.isAlphabetic }
        let rightToLeft = letter.map { (0x0590...0x08FF).contains($0.value) } ?? arabic
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = rightToLeft ? .rightToLeft : .leftToRight
        style.alignment = rightToLeft ? .right : .left
        style.minimumLineHeight = font.pointSize * spacing
        style.maximumLineHeight = font.pointSize * spacing
        let scaledFont: UIFont = font.withSize(font.pointSize * spacing / 1.5)
        return [.font: scaledFont, .foregroundColor: color, .paragraphStyle: style]
    }

    static func attributed(_ text: String, font: UIFont, spacing: CGFloat, color: UIColor, arabic: Bool) -> NSMutableAttributedString {
        let result = NSMutableAttributedString(string: text)
        let source = text as NSString
        var location = 0
        while location < source.length {
            let range = source.paragraphRange(for: NSRange(location: location, length: 0))
            result.setAttributes(attributes(source.substring(with: range), font: font, spacing: spacing, color: color, arabic: arabic), range: range)
            location = NSMaxRange(range)
        }
        applyEquations(to: result, source: source, font: font.withSize(font.pointSize * spacing / 1.5), color: color)
        return result
    }
}
