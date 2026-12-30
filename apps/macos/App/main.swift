import SwiftUI

struct PinVietApp: App {
    var body: some Scene {
        Window("PinViet", id: "chinh") { MainView() }
            .defaultSize(width: 860, height: 640)
            .commands { CommandGroup(replacing: .newItem) {} }
    }
}
PinVietApp.main()
