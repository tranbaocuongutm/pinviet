import AppKit
import InputMethodKit

let app = NSApplication.shared
// Phải giữ tham chiếu suốt đời tiến trình, nếu không hệ thống mất kết nối tới bộ gõ.
let server = IMKServer(name: Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String,
                       bundleIdentifier: Bundle.main.bundleIdentifier)
app.run()
