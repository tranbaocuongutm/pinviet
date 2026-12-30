import AppIntents
import AVFoundation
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

/// Mô hình nghe TinyASR. Chỉ nằm trong RAM từ lúc bấm micro tới lúc nói xong.
/// Mọi việc chạy trên `line` theo thứ tự, nên lời nói lúc còn đang nạp vẫn được giữ lại.
final class Ear: @unchecked Sendable {
    private let line = DispatchQueue(label: "pinviet.ear", qos: .userInitiated)
    private var raw: OpaquePointer?
    private let heard: @Sendable (String) -> Void

    init(_ language: String, heard: @escaping @Sendable (String) -> Void, failed: @escaping @Sendable () -> Void) {
        self.heard = heard
        line.async { [self] in
            let file = { (n: String, e: String) in Bundle.main.path(forResource: n, ofType: e) ?? "" }
            raw = pv_ear_open(file(language, "tzf"), file("vad", "onnx"), language)
            if raw == nil { failed() }
        }
    }
    deinit { pv_ear_free(raw) }

    private static func take(_ p: UnsafeMutablePointer<CChar>?) -> String {
        guard let p else { return "" }
        defer { pv_string_free(p) }
        return String(cString: p)
    }

    func push(_ pcm: [Float]) {
        line.async { [self] in
            if let raw, pv_ear_push(raw, pcm, pcm.count) { heard(Self.take(pv_ear_text(raw))) }
        }
    }

    func finish() async -> String {
        await withCheckedContinuation { done in
            line.async { [self] in
                let text = raw.map { Self.take(pv_ear_finish($0)) } ?? ""
                pv_ear_free(raw)
                raw = nil
                done.resume(returning: text)
            }
        }
    }
}

/// Mở micro và chuyển lời nói thành chữ, hoàn toàn trên máy.
@MainActor
final class Listener: ObservableObject {
    @Published var text = ""
    @Published var on = false
    @Published var problem = ""
    /// 0...1, để vòng sóng quanh nút phồng theo giọng nói.
    @Published var level: CGFloat = 0
    var onEnd: () -> Void = {}

    private var audio: AVAudioEngine?
    private var ear: Ear?
    private var quiet: Task<Void, Never>?
    private var round = 0

    func start(_ language: String) async {
        guard !on else { return }
        problem = ""
        text = ""
        guard await withCheckedContinuation({ c in AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) } }) else {
            return problem = "PinViet cần quyền Micro. Bật trong Cài đặt."
        }
        let audio = AVAudioEngine()
        let ear = Ear(language) { [weak self] heard in
            Task { @MainActor in
                guard let self, self.on, heard != self.text else { return }
                self.text = heard
                self.waitForSilence()
            }
        } failed: { [weak self] in
            Task { @MainActor in
                self?.stop()
                self?.problem = "Không mở được phần nghe. Thử đóng bớt app khác."
            }
        }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.record, mode: .measurement, options: .duckOthers)
            try s.setActive(true, options: .notifyOthersOnDeactivation)
            let input = audio.inputNode, format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, let tap = Self.tap(ear, format, { [weak self] v in Task { @MainActor in self?.level = v } }) else {
                return problem = "Không tìm thấy micro."
            }
            input.installTap(onBus: 0, bufferSize: 4096, format: format, block: tap)
            audio.prepare()
            try audio.start()
        } catch {
            return problem = "Không mở được micro."
        }
        (self.audio, self.ear, on) = (audio, ear, true)
        waitForSilence(6)
    }

    /// Đổi âm thanh của micro về 16 kHz một kênh cho mô hình. Chạy trên luồng âm thanh.
    private nonisolated static func tap(_ ear: Ear, _ format: AVAudioFormat, _ level: @escaping @Sendable (CGFloat) -> Void) -> AVAudioNodeTapBlock? {
        guard let want = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let change = AVAudioConverter(from: format, to: want) else { return nil }
        return { buffer, _ in
            let room = AVAudioFrameCount(Double(buffer.frameLength) * 16000 / format.sampleRate) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: want, frameCapacity: room) else { return }
            var given = false
            change.convert(to: out, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            guard let d = out.floatChannelData?[0], out.frameLength > 0 else { return }
            let pcm = Array(UnsafeBufferPointer(start: d, count: Int(out.frameLength)))
            ear.push(pcm)
            level(CGFloat(min(1, (pcm.reduce(0) { $0 + $1 * $1 } / Float(pcm.count)).squareRoot() * 9)))
        }
    }

    /// Ngừng nói một lúc là tự dừng, khỏi phải bấm lần nữa.
    private func waitForSilence(_ seconds: Double = 2) {
        quiet?.cancel()
        quiet = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            if !Task.isCancelled { self?.stop() }
        }
    }

    /// `drop`: bỏ luôn câu đang nói, dùng khi đổi tiếng hoặc rời trang.
    func stop(drop: Bool = false) {
        let mine = round
        if drop { round += 1 }
        guard on, let ear else { return }
        on = false
        level = 0
        quiet?.cancel()
        audio?.stop()
        audio?.inputNode.removeTap(onBus: 0)
        (audio, self.ear) = (nil, nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        Task {
            let last = await ear.finish()
            guard !on, mine == round else { return } // đã bỏ, hoặc đã nghe lượt mới
            if !last.isEmpty { text = last }
            if !text.isEmpty { onEnd() } else if problem.isEmpty { problem = "Chưa nghe được gì. Chạm micro và nói lại." }
        }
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
            .onDisappear { ear.stop(drop: true) }
            .onChange(of: ear.text) { if !$0.isEmpty { text = $0 } }
            .onChange(of: chinese) { _ in ear.stop(drop: true); text = ""; out = "" }
            .onChange(of: style) { _ in work() }
        }
    }

    private var mic: some View {
        Button {
            typing = false
            if ear.on { ear.stop() } else { out = ""; Task { await ear.start(chinese ? "zh" : "vi") } }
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
            .buttonStyle(.bordered).font(.callout).lineLimit(1).minimumScaleFactor(0.7)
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
