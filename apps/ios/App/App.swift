import SwiftUI

@main
struct PinVietApp: App {
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Form {
                    Section("Bật bàn phím") {
                        Text("1. Mở Cài đặt > Cài đặt chung > Bàn phím > Bàn phím > Thêm bàn phím mới.")
                        Text("2. Chọn PinViet. Không cần bật Cho phép truy cập đầy đủ.")
                        Text("3. Trong ứng dụng bất kỳ, giữ phím quả địa cầu rồi chọn PinViet.")
                        Button("Mở Cài đặt") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                    Section("Gõ thử") {
                        TextField("woaiyuenan", text: $text, axis: .vertical)
                            .font(.title2).lineLimit(3...6).focused($focused)
                            .accessibilityIdentifier("try")
                    }
                    CreditSections()
                }
                .navigationTitle("PinViet")
            }
        }
    }
}
