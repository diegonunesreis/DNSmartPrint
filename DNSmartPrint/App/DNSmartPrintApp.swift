import SwiftUI

@main
struct DNSmartPrintApp: App {
    var body: some Scene {
        WindowGroup("DN Smart Print") { MainView() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1120, height: 760)
    }
}
