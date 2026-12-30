import SwiftUI

struct StudioLogo: View {
    let size: CGFloat
    private static let image = Bundle.main.url(forResource: "ceestudio", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    var body: some View {
        if let i = Self.image { Image(nsImage: i).resizable().frame(width: size, height: size).accessibilityHidden(true) }
    }
}

struct CreditsView: View {
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    StudioLogo(size: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PinViet \(version)").font(.title2.bold())
                        Text("Cee Studio và Trần Bảo Cường làm, cùng cộng đồng.")
                        Text("Miễn phí, mã nguồn mở theo giấy phép MIT.").foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            CreditSections()
        }
        .formStyle(.grouped)
    }
}
