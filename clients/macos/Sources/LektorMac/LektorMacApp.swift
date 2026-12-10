import SwiftUI

@main
struct LektorMacApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra("Lektor", systemImage: "pencil.and.outline") {
            PopoverContentView(state: state)
        }
        .menuBarExtraStyle(.window)
    }
}
