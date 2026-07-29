import SwiftUI
@_exported import LitoralCore

@main
struct LitoralPriceTrackerApp: App {
    @StateObject private var db = DatabaseManager()

    var body: some Scene {
        WindowGroup("Litoral — Preços") {
            ContentView()
                .environmentObject(db)
                .frame(minWidth: 1000, minHeight: 700)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
