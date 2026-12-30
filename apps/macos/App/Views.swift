import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case start = "Bắt đầu", typing = "Gõ", review = "Chấm câu", words = "Từ của tôi", repair = "Kiểm tra & sửa", about = "Giới thiệu"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .start: "sparkles"
        case .typing: "keyboard"
        case .review: "checkmark.bubble"
        case .words: "character.book.closed"
        case .repair: "wrench.and.screwdriver"
        case .about: "info.circle"
        }
    }
}

struct MainView: View {
    @StateObject var installer = Installer()
    @State var pane: Pane? = .start

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { p in Label(p.rawValue, systemImage: p.icon).tag(p).padding(.vertical, 3) }
                .navigationSplitViewColumnWidth(190)
                .safeAreaInset(edge: .bottom) {
                    Button { pane = .about } label: {
                        HStack(spacing: 8) { StudioLogo(size: 20); Text("Dự án của Cee Studio").font(.callout) }
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary).padding(12)
                }
        } detail: {
            PaneView(pane: pane ?? .start, installer: installer).navigationTitle((pane ?? .start).rawValue)
        }
        .frame(minWidth: 760, minHeight: 540)
        .task { await installer.check() }
    }
}

struct PaneView: View {
    let pane: Pane
    @ObservedObject var installer: Installer
    var body: some View {
        switch pane {
        case .start: StartView(installer: installer)
        case .typing: TypingView()
        case .review: ReviewView()
        case .words: WordsView()
        case .repair: RepairView(installer: installer)
        case .about: CreditsView()
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct StartView: View {
    @ObservedObject var installer: Installer
    @State private var sample = ""
    private var stale: Bool { installer.installed && installer.steps[.fresh] != .good }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PinViet").font(.system(size: 30, weight: .bold))
                        Text("Gõ tiếng Trung, hiểu bằng tiếng Việt").foregroundStyle(.secondary)
                    }
                }
                Card {
                    HStack {
                        Image(systemName: installer.ready ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                            .font(.system(size: 26)).foregroundStyle(installer.ready ? .green : .accentColor)
                        Text(installer.ready ? "PinViet đang sẵn sàng" : installer.busy ? "Đang kiểm tra…" : stale ? "Có bản mới để cập nhật" : installer.installed ? "Còn vài bước nữa" : "Cài PinViet vào máy này")
                            .font(.headline)
                        Spacer()
                        if !installer.ready {
                            Button(stale ? "Cập nhật" : installer.installed ? "Làm tiếp" : "Cài đặt") { Task { await installer.install() } }
                                .buttonStyle(.borderedProminent).controlSize(.large).disabled(installer.busy)
                        }
                    }
                    if !installer.message.isEmpty { Text(installer.message) }
                    if !installer.ready, installer.installed || installer.busy { StepList(installer: installer) }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: installer.steps)
                Card {
                    Text("Gõ thử").font(.headline)
                    TextField("woxianghe", text: $sample).textFieldStyle(.roundedBorder).font(.system(size: 20))
                    Text("Chọn PinViet ở thanh menu trước khi gõ.").font(.callout).foregroundStyle(.secondary)
                }
                Card {
                    Text("Phím tắt").font(.headline)
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                        row("Shift", "Đổi Trung và Việt. Chạm tiếp để sang Dịch")
                        row("Shift phải", "Vào thẳng Dịch, chạm lần nữa để ra")
                        row("Dấu cách", "Nhận từ đang chọn")
                        row("1 đến 9", "Chọn từ theo số")
                        row("Tab", "Sửa câu vừa gõ sai")
                        row("Bôi đen chữ Hán", "Enter sửa câu đang xem, Shift + Enter sửa hết")
                        row("Esc", "Đóng khung")
                    }
                }
            }
            .padding(24)
        }
    }
    private func row(_ key: String, _ what: String) -> some View {
        GridRow { Text(key).fontWeight(.semibold); Text(what).foregroundStyle(.secondary) }
    }
}

struct StepList: View {
    @ObservedObject var installer: Installer
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Installer.Step.allCases) { s in
                let state = installer.steps[s] ?? .waiting
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    mark(state).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.rawValue).foregroundStyle(state == .waiting ? .secondary : .primary)
                        if case let .bad(why) = state { Text(why).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: installer.steps)
    }
    @ViewBuilder private func mark(_ s: Installer.State) -> some View {
        switch s {
        case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .running: ProgressView().controlSize(.small)
        case .good: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).transition(.scale)
        case .bad: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).transition(.scale)
        }
    }
}

struct RepairView: View {
    @ObservedObject var installer: Installer
    @State private var asking = false
    private var broken: Bool { installer.steps.values.contains { if case .bad = $0 { true } else { false } } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("PinViet không hiện, gõ không ra chữ, hay vừa cập nhật macOS? Bấm một nút để tìm chỗ hỏng và sửa.")
                Card {
                    StepList(installer: installer)
                    HStack {
                        Button(broken ? "Sửa tự động" : "Kiểm tra lại") { Task { await installer.check(repair: broken) } }
                            .buttonStyle(.borderedProminent).disabled(installer.busy)
                        Button("Mở cài đặt Bàn phím") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) }
                    }
                    .padding(.top, 4)
                    if !installer.message.isEmpty { Text(installer.message) }
                }
                if installer.installed {
                    Button("Gỡ PinViet khỏi máy…", role: .destructive) { asking = true }.disabled(installer.busy)
                        .confirmationDialog("Gỡ bộ gõ PinViet?", isPresented: $asking) {
                            Button("Gỡ", role: .destructive) { Task { await installer.uninstall() } }
                        } message: { Text("Bộ gõ được chuyển vào Thùng rác. Từ riêng và dữ liệu đã học vẫn giữ lại.") }
                }
            }
            .padding(24)
        }
    }
}

struct Pref: View {
    let key: Prefs.Key, title: String, note: String
    @State private var on: Bool
    init(_ key: Prefs.Key, _ title: String, _ note: String = "") {
        self.key = key; self.title = title; self.note = note
        _on = State(initialValue: Prefs.on(key))
    }
    var body: some View {
        Toggle(isOn: $on) {
            Text(title)
            if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.secondary) }
        }
        .onChange(of: on) { v in Prefs.store.set(v, forKey: key.rawValue); Words.announce() }
    }
}

struct Pick: View {
    let key: Prefs.Key, title: String, options: [(Int, String)]
    @State private var value: Int
    init(_ key: Prefs.Key, _ title: String, _ options: [(Int, String)]) {
        self.key = key; self.title = title; self.options = options
        _value = State(initialValue: Prefs.number(key))
    }
    var body: some View {
        Picker(title, selection: $value) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }
            .onChange(of: value) { v in Prefs.store.set(v, forKey: key.rawValue); Words.announce() }
    }
}

struct TypingView: View {
    var body: some View {
        Form {
            Section("Gõ pinyin") {
                Pref(.guess, "Đoán từ kế tiếp", "Hiện …茶, …水 ngay khi đang gõ 我想喝.")
                Pref(.fuzzy, "Bỏ qua lẫn z/zh, c/ch, s/sh", "Gõ zongguo vẫn ra 中国 và nhắc âm chuẩn.")
                Pref(.traditional, "Ra chữ phồn thể")
            }
            Section("Chấm và sửa câu") {
                Pref(.reviewTyped, "Chấm ngay khi gõ xong câu", "Chỉ hiện khi chắc chắn có lỗi. Bấm Tab để sửa.")
                Pref(.reviewSelection, "Chấm khi bôi đen chữ Hán")
                Pick(.motion, "Hoạt ảnh khi sửa", [(0, "Tắt"), (1, "Nhẹ"), (2, "Mạnh")])
            }
            Section("Dịch Việt sang Trung") {
                Pick(.style, "Văn phong mặc định", Style.allCases.map { ($0.rawValue, $0.title) })
                Pref(.ai, "Gợi ý thêm bằng Apple Intelligence", "Chạy trên máy. Tắt đi thì nhẹ máy hơn.")
            }
            Section("Khung gợi ý") {
                Pick(.size, "Cỡ khung", [(90, "Nhỏ"), (100, "Vừa"), (120, "Lớn"), (145, "Rất lớn")])
            }
        }
        .formStyle(.grouped)
    }
}

/// Chấm và sửa một đoạn ngay trong app, kèm bảng lỗi hay gặp.
struct ReviewView: View {
    struct Item: Identifiable { let id: Int; let check: Check; var fixed = false }
    static let engine: Engine = { Engine.bundle = Bundle(url: Installer.packed) ?? .main; return Engine() }()

    @State var text = "都我们是学生。我想见面你。我去学校昨天。我想喝咖啡。"
    @State var items: [Item] = []
    private var wrong: Int { items.filter { $0.check.wrong && !$0.fixed }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextEditor(text: $text).font(.system(size: 18)).frame(height: 84).scrollContentBackground(.hidden)
                    .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onChange(of: text) { t in if t != items.map(shown).joined() { check() } }
                HStack {
                    Text(items.isEmpty ? "Dán đoạn tiếng Trung vào ô trên." : wrong > 0 ? "\(wrong) câu nên sửa" : "Không còn lỗi nào PinViet nhận ra")
                        .font(.headline).foregroundStyle(wrong > 0 ? Color.red : .primary)
                    Spacer()
                    if wrong > 0 { Button("Sửa hết") { items.indices.forEach(fix) }.buttonStyle(.borderedProminent) }
                }
                ForEach(items) { item in Card { row(item) } }
                mistakes
            }
            .padding(24)
        }
        .onAppear { if items.isEmpty { check() } }
    }

    private func shown(_ i: Item) -> String { i.fixed ? i.check.fixed : i.check.text }
    private func check() {
        items = Self.engine.check(text).filter { !$0.pinyin.isEmpty || !$0.text.isEmpty }.enumerated().map { Item(id: $0.offset, check: $0.element) }
    }
    private func fix(_ i: Int) {
        guard items[i].check.wrong, !items[i].fixed else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { items[i].fixed = true }
        text = items.map(shown).joined()
    }

    @ViewBuilder private func row(_ item: Item) -> some View {
        let c = item.check, trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if item.fixed {
            FixView(old: trim(c.text), new: trim(c.fixed), change: Self.engine.changes(trim(c.text), trim(c.fixed)), size: 24)
            Text(c.body).foregroundStyle(.secondary)
            Button("Hoàn tác") {
                withAnimation { items[item.id].fixed = false }
                text = items.map(shown).joined()
            }
        } else {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trim(c.text)).font(.system(size: 24, weight: .medium))
                    Text(c.before).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if c.wrong { Button("Sửa câu này") { fix(item.id) } } else { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
            }
            Text(c.wrong ? c.reason : c.gloss).fontWeight(c.wrong ? .bold : .regular).foregroundStyle(c.wrong ? .primary : .secondary)
        }
    }

    @ViewBuilder private var mistakes: some View {
        let list = Self.engine.mistakes.sorted { $0.value > $1.value }.prefix(6)
        if !list.isEmpty {
            Text("Lỗi bạn hay gặp").font(.headline).padding(.top, 6)
            Card {
                let most = CGFloat(list.first?.value ?? 1)
                ForEach(list, id: \.key) { m in
                    HStack {
                        Text(m.key)
                        Spacer()
                        Capsule().fill(Color.accentColor.gradient).frame(width: max(8, 130 * CGFloat(m.value) / most), height: 8)
                        Text("\(m.value) lần").monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
                    }
                }
            }
        }
    }
}

struct WordsView: View {
    @State private var list = Words.all()
    @State private var text = ""
    @State private var pinyin = ""
    @State private var gloss = ""
    @State private var problem = ""
    @State private var known = ReviewView.engine.known(12)
    @State private var asking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Card {
                    Text("Thêm từ").font(.headline)
                    HStack {
                        TextField("奶茶", text: $text).frame(width: 110)
                        TextField("nai3 cha2", text: $pinyin).frame(width: 150)
                        TextField("trà sữa", text: $gloss)
                        Button("Thêm", action: add).buttonStyle(.borderedProminent)
                    }
                    .textFieldStyle(.roundedBorder).onSubmit(add)
                    if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
                    ForEach(list) { w in
                        HStack {
                            Text(w.text).font(.system(size: 19)).frame(width: 110, alignment: .leading)
                            Text(w.pinyin).foregroundStyle(.secondary).frame(width: 150, alignment: .leading)
                            Text(w.gloss)
                            Spacer()
                            Button { Words.remove(w); list = Words.all() } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).accessibilityLabel("Xoá \(w.text)")
                        }
                    }
                    .animation(.default, value: list)
                }
                if !known.isEmpty {
                    Text("Từ bạn gõ nhiều nhất").font(.headline)
                    Card {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 10) {
                            ForEach(known, id: \.text) { w in
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(w.text).font(.system(size: 19))
                                    Text("\(w.pinyin) · \(w.gloss)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                        Button("Quên thói quen gõ…", role: .destructive) { asking = true }
                            .confirmationDialog("Quên mọi thói quen gõ đã học?", isPresented: $asking) {
                                Button("Quên hết", role: .destructive, action: forget)
                            } message: { Text("PinViet sẽ xếp gợi ý như lúc mới cài. Từ riêng bạn thêm vẫn còn. Không hoàn tác được.") }
                    }
                }
            }
            .padding(24)
        }
    }
    private func add() {
        do {
            try Words.add(text, pinyin, gloss)
            (text, pinyin, gloss, problem) = ("", "", "", "")
            list = Words.all()
        } catch { problem = error.localizedDescription }
    }
    private func forget() {
        try? FileManager.default.removeItem(at: Engine.learnedURL)
        Words.announce()
        known = []
    }
}
