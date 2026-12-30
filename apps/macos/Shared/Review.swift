import SwiftUI

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Chấm và sửa một đoạn ngay trong app, kèm bảng lỗi hay gặp.
struct ReviewView: View {
    struct Item: Identifiable { let id: Int; let check: Check; var fixed = false }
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
        items = Engine.app.check(text).filter { !$0.pinyin.isEmpty || !$0.text.isEmpty }.enumerated().map { Item(id: $0.offset, check: $0.element) }
    }
    private func fix(_ i: Int) {
        guard items[i].check.wrong, !items[i].fixed else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { items[i].fixed = true }
        text = items.map(shown).joined()
    }

    @ViewBuilder private func row(_ item: Item) -> some View {
        let c = item.check, trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if item.fixed {
            FixView(old: trim(c.text), new: trim(c.fixed), change: Engine.app.changes(trim(c.text), trim(c.fixed)), size: 24)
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
        let list = Engine.app.mistakes.sorted { $0.value > $1.value }.prefix(6)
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
