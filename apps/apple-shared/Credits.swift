import SwiftUI

/// Ghi công đọc từ ghi-cong.txt, một tệp dùng chung cho Mac, iPhone và Android.
struct Credit: Identifiable {
    let group, name, role: String
    let link: URL
    var id: String { name }

    static let all: [Credit] = {
        guard let url = Bundle.main.url(forResource: "ghi-cong", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap {
            let c = $0.components(separatedBy: "|")
            guard c.count == 4, let link = URL(string: c[3]) else { return nil }
            return Credit(group: c[0], name: c[1], role: c[2], link: link)
        }
    }()
    static var groups: [String] { all.reduce(into: []) { if $0.last != $1.group { $0.append($1.group) } } }
}

/// Các mục ghi công, đặt trong Form hoặc List.
struct CreditSections: View {
    var body: some View {
        ForEach(Credit.groups, id: \.self) { g in
            Section(g) {
                ForEach(Credit.all.filter { $0.group == g }) { c in
                    Link(destination: c.link) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.name).fontWeight(.semibold).foregroundColor(.primary)
                                Text(c.role).font(.callout).foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right").foregroundColor(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                }
            }
        }
    }
}
