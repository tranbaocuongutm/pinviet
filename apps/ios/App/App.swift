import SwiftUI

@main
struct PinVietApp: App {
    @AppStorage("tab") private var tab = 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                StartView().tabItem { Label("Bàn phím", systemImage: "keyboard") }.tag(0)
                SpeakView().tabItem { Label("Nói", systemImage: "mic") }.tag(1)
                LookupView().tabItem { Label("Tra từ", systemImage: "magnifyingglass") }.tag(2)
                NavigationStack { ReviewView().navigationTitle("Chấm câu") }.tabItem { Label("Chấm câu", systemImage: "wand.and.stars") }.tag(3)
                NavigationStack {
                    List {
                        Section { Text("PinViet giúp người Việt gõ tiếng Trung: gõ tới đâu hiểu tới đó.") }
                        Section("Riêng tư") {
                            Text("Bàn phím không dùng mạng và không xin truy cập đầy đủ. Những gì PinViet học từ cách bạn gõ chỉ nằm trên iPhone này.")
                            Link("Quyền riêng tư", destination: URL(string: "https://ceestudio.app/vi/privacy/pinviet/")!)
                        }
                        CreditSections()
                    }
                    .navigationTitle("Giới thiệu")
                }
                .tabItem { Label("Giới thiệu", systemImage: "info.circle") }.tag(4)
            }
            .tint(Color("Brand"))
        }
    }
}

/// Bật bàn phím, gõ thử, và cách dùng.
struct StartView: View {
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
            List {
                Section {
                    step(1, "Mở Cài đặt, vào Bàn phím", "Bật PinViet. Không cần bật Cho phép truy cập đầy đủ.")
                    step(2, "Chạm vào ô gõ thử bên dưới", "Giữ quả địa cầu rồi chọn PinViet.")
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: { Text("Mở Cài đặt").fontWeight(.semibold).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large).listRowSeparator(.hidden)
                } header: { Text("Bật bàn phím") }
                Section("Gõ thử") {
                    TextField("woaiyuenan", text: $text, axis: .vertical)
                        .font(.title2).lineLimit(2...5).focused($focused).id("try")
                }
                Section("Trên bàn phím") {
                    tip("中 / Việt", "character.textbox", "Đổi giữa gõ pinyin và gõ tiếng Việt. Gõ cam on cũng ra 谢谢.")
                    tip("Dịch sang Trung", "character.bubble", "Gõ hoặc đọc câu tiếng Việt rồi chạm nút Dịch.")
                    tip("Sửa câu", "wand.and.stars", "Hiện khi câu tiếng Trung có lỗi. Chạm để xem chữ chạy về đúng chỗ.")
                    tip("Nút micro của iPhone", "mic", "Ở góc dưới bàn phím. Đang ở 中 thì nói tiếng Trung, ở Việt thì nói tiếng Việt.")
                    tip("Dời con trỏ", "arrow.left.and.right", "Kéo ngang trên phím cách.")
                    tip("Cài đặt", "gearshape", "Âm thanh, độ nhạy, độ dừng, chiều cao phím.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            // PinViet cao hơn bàn phím của iPhone; đổi sang nó thì cuộn lại để ô gõ thử không bị che.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                if focused { withAnimation { scroll.scrollTo("try", anchor: .center) } }
            }
            }
            .navigationTitle("PinViet")
        }
    }

    private func step(_ n: Int, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.headline).foregroundStyle(.white).frame(width: 28, height: 28).background(Color("Brand"), in: Circle())
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(body).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
    private func tip(_ title: String, _ icon: String, _ body: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) { Text(title).fontWeight(.semibold); Text(body).font(.callout).foregroundStyle(.secondary) }
        } icon: { Image(systemName: icon).foregroundStyle(Color("Brand")) }
    }
}
