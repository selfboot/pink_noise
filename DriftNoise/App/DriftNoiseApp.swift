import SwiftData
import SwiftUI

@main
struct DriftNoiseApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appModel = AppModel()
    @StateObject private var purchases: PurchaseManager

    init() {
        let manager = PurchaseManager()
        manager.configure()
        _purchases = StateObject(wrappedValue: manager)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appModel)
                .environmentObject(purchases)
        }
        .modelContainer(for: SceneRecord.self)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                appModel.audio.verifyPlaybackHealth()
                Task { await purchases.refreshStatus() }
            }
        }
    }
}
