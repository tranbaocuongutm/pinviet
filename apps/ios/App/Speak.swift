import AppIntents
import AVFoundation
import Speech
import SwiftUI

/// Dịch Việt sang Trung: dùng bộ dịch của iPhone, không có thì ghép nháp từ từ điển.
@MainActor
enum Interpreter {
    private static let translator = Translator()
    static func chinese(_ vietnamese: String, _ style: Style) async -> (text: String, draft: Bool)? {
        if let t = await translator.once(vietnamese) { return (Engine.app.restyle(t, style), false) }
        return Engine.app.draft(vietnamese).map { (Engine.app.restyle($0, style), true) }
    }
}

/// Đọc to tiếng Trung bằng giọng có sẵn của máy.
@MainActor
enum Voice {
    private static let synth = AVSpeechSynthesizer()
    static func say(_ text: String) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
        synth.speak(u)
    }
}

/// Nghe micro và chuyển thành chữ. Máy hỗ trợ thì nhận dạng ngay trên máy.
@MainActor
final class Listener: ObservableObject {
    @Published var text = ""
    @Published var on = false
    @Published var problem = ""
    /// 0...1, để vòng sóng quanh nút phồng theo giọng nói.
    @Published var level: CGFloat = 0
    var onEnd: () -> Void = {}

    private let audio = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var quiet: Task<Void, Never>?

    func start(_ language: String) async {
        problem = ""
        text = ""
        guard await withCheckedContinuation({ c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }),
              await withCheckedContinuation({ c in AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) } }) else {
            return problem = "PinViet cần quyền Micro và Nhận dạng giọng nói. Bật trong Cài đặt."
        }
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: language)), r.isAvailable else {
            return problem = "iPhone chưa nhận dạng được tiếng này lúc này. Thử lại khi có mạng."
        }
        let q = SFSpeechAudioBufferRecognitionRequest()
        q.requiresOnDeviceRecognition = r.supportsOnDeviceRecognition
        q.addsPunctuation = true
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.record, mode: .measurement, options: .duckOthers)
            try s.setActive(true, options: .notifyOthersOnDeactivation)
            let input = audio.inputNode, format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { return problem = "Không tìm thấy micro." }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(q) { [weak self] v in
                Task { @MainActor in self?.level = v }
            })
            audio.prepare()
            try audio.start()
        } catch {
            return problem = "Không mở được micro."
        }
        request = q
        on = true
        task = r.recognitionTask(with: q) { [weak self] result, error in
            let heard = result?.bestTranscription.formattedString, last = result?.isFinal == true || error != nil
            Task { @MainActor in
                guard let self, self.on else { return }
                if let heard, heard != self.text { self.text = heard; self.waitForSilence() }
                if last { self.stop() }
            }
        }
        waitForSilence(6)
    }

    /// Chạy trên luồng âm thanh nên tách khỏi luồng chính.
    private nonisolated static func tap(_ q: SFSpeechAudioBufferRecognitionRequest, _ level: @escaping @Sendable (CGFloat) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            q.append(buffer)
            guard let d = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += d[i] * d[i] }
            level(CGFloat(min(1, (sum / Float(buffer.frameLength)).squareRoot() * 9)))
        }
    }

    /// Ngừng nói một lúc là tự dừng, khỏi phải bấm lần nữa.
    private func waitForSilence(_ seconds: Double = 1.8) {
        quiet?.cancel()
        quiet = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            if !Task.isCancelled { self?.stop() }
        }
    }

    func stop() {
        guard on else { return }
        on = false
        level = 0
        quiet?.cancel()
        audio.stop()
        audio.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if text.isEmpty { problem = "Chưa nghe được gì. Chạm micro và nói lại." } else { onEnd() }
    }
}

/// Câu tiếng Trung với pinyin dưới từng chữ.
struct Hanzi: View {
    let text: String
    var size: CGFloat = 30
    var body: some View {
        let py = Engine.app.changes(text, text).pinyin.new
        Flow {
            ForEach(Array(text.unicodeScalars.enumerated()), id: \.offset) { i, c in
                VStack(spacing: 1) {
                    Text(String(c)).font(.system(size: size, weight: .medium))
                    Text(py.indices.contains(i) && !py[i].isEmpty ? py[i] : " ").font(.system(size: size * 0.45)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 2).padding(.bottom, 4)
            }
        }
        .accessibilityElement().accessibilityLabel(text)
    }
}

/// Nói tiếng Việt ra tiếng Trung; nói tiếng Trung thì xem pinyin, nghĩa và chỗ sai.
struct SpeakView: View {
    @StateObject private var ear = Listener()
    @AppStorage("nghe") private var chinese = false
    @AppStorage("style") private var style = 0
    @State private var text = ""
    @State private var out = ""
    @State private var draft = false
    @State private var busy = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Picker("Tiếng", selection: $chinese) { Text("Nói tiếng Việt").tag(false); Text("Nói tiếng Trung").tag(true) }.pickerStyle(.segmented)
                    Card {
                        TextField(chinese ? "Nói hoặc gõ câu tiếng Trung" : "Nói hoặc gõ câu tiếng Việt", text: $text, axis: .vertical)
                            .font(.title3).lineLimit(2...6).focused($typing).submitLabel(.done)
                            .onSubmit { typing = false; work() }
                            .onChange(of: text) { t in if t.last == "\n" { text.removeLast(); typing = false; work() } }
                    }
                    mic
                    if !ear.problem.isEmpty { Text(ear.problem).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    if busy { ProgressView() } else if !out.isEmpty { result }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Nói")
            .onAppear { ear.onEnd = { text = ear.text; work() } }
            .onDisappear { ear.stop() }
            .onChange(of: ear.text) { if !$0.isEmpty { text = $0 } }
            .onChange(of: chinese) { _ in ear.stop(); text = ""; out = "" }
            .onChange(of: style) { _ in work() }
        }
    }

    private var mic: some View {
        Button {
            typing = false
            if ear.on { ear.stop() } else { Task { await ear.start(chinese ? "zh-CN" : "vi-VN") } }
        } label: {
            Image(systemName: ear.on ? "stop.fill" : "mic.fill").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 88, height: 88)
                .background(ear.on ? Color.red.gradient : Color("Brand").gradient, in: Circle())
                .background { Circle().fill((ear.on ? Color.red : Color("Brand")).opacity(0.18)).scaleEffect(1.12 + ear.level * 0.6) }
                .animation(.easeOut(duration: 0.12), value: ear.level)
        }
        .buttonStyle(.plain).padding(16)
        .accessibilityLabel(ear.on ? "Dừng nghe" : "Bắt đầu nói")
    }

    private var result: some View {
        Card {
            Hanzi(text: out)
            let c = Engine.app.annotate(out, query: nil, limit: 0).first
            if let c, !c.gloss.isEmpty { Text(c.gloss).foregroundStyle(.secondary) }
            if draft {
                Text("Bản nháp ghép từ từ điển. Mở app Dịch của iPhone, tải tiếng Việt và tiếng Trung để dịch đúng câu.").font(.callout).foregroundStyle(.orange)
            }
            if chinese, let w = Engine.app.check(out).first(where: \.wrong) {
                Divider()
                Text(w.reason).font(.headline)
                FixView(old: w.text, new: w.fixed, change: Engine.app.changes(w.text, w.fixed), size: 26)
            }
            if !chinese { Picker("Giọng văn", selection: $style) { ForEach(Style.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } }.pickerStyle(.segmented) }
            HStack {
                Button { Voice.say(out) } label: { Label("Nghe", systemImage: "speaker.wave.2.fill").frame(maxWidth: .infinity) }
                Button { UIPasteboard.general.string = out } label: { Label("Chép", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }
                ShareLink(item: out) { Label("Gửi", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
            }
            .buttonStyle(.bordered).controlSize(.large).lineLimit(1)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func work() {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return }
        if chinese { return withAnimation(.snappy) { out = source; draft = false } }
        busy = true
        Task {
            let r = await Interpreter.chinese(source, Style(rawValue: style) ?? .standard)
            withAnimation(.snappy) {
                busy = false
                (out, draft) = (r?.text ?? "", r?.draft ?? false)
                if r == nil { ear.problem = "Chưa dịch được câu này." }
            }
        }
    }
}

/// Tra bằng tiếng Việt, Hán Việt hoặc pinyin.
struct LookupView: View {
    @State private var query = ""
    @State private var found: [Candidate] = []

    var body: some View {
        NavigationStack {
            List(found) { c in
                Button { Voice.say(c.text) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(c.text).font(.system(size: 26, weight: .medium))
                                Text(c.pinyin).foregroundStyle(.secondary)
                            }
                            Text(c.gloss).font(.callout)
                            if !c.hanviet.isEmpty { Text("Hán Việt: \(c.hanviet)").font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Image(systemName: "speaker.wave.2").foregroundStyle(Color("Brand"))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { Button { UIPasteboard.general.string = c.text } label: { Label("Chép", systemImage: "doc.on.doc") } }
            }
            .overlay {
                if found.isEmpty {
                    Text(query.isEmpty ? "Gõ tiếng Việt, Hán Việt hoặc pinyin.\nVí dụ: cảm ơn, cam on, xiexie" : "Không thấy từ này")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "cảm ơn")
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .navigationTitle("Tra từ")
            .onChange(of: query) { found = $0.isEmpty ? [] : Engine.app.lookup($0, limit: 30) }
        }
    }
}

/// "Hey Siri, dịch bằng PinViet". Dùng được cả trong app Phím tắt.
struct TranslateIntent: AppIntent {
    static var title: LocalizedStringResource = "Dịch sang tiếng Trung"
    static var description = IntentDescription("Dịch câu tiếng Việt sang tiếng Trung, kèm pinyin.")
    @Parameter(title: "Câu tiếng Việt", requestValueDialog: "Bạn muốn nói gì bằng tiếng Trung?") var text: String

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let r = await Interpreter.chinese(text, Style(rawValue: Prefs.number(.style)) ?? .standard)
        guard let r else { return .result(value: "", dialog: "PinViet chưa dịch được câu này.") }
        let note = r.draft ? " Đây là bản nháp ghép từ." : ""
        return .result(value: r.text, dialog: "\(r.text)\n\(Engine.app.pinyin(r.text))\(note)")
    }
}

struct Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TranslateIntent(), phrases: ["Dịch bằng \(.applicationName)", "Translate with \(.applicationName)"],
                    shortTitle: "Dịch sang Trung", systemImageName: "character.bubble")
    }
}
