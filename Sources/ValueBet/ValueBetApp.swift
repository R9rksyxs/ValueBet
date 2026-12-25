import SwiftUI

@main
struct ValueBetApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 560)
                .task {
                    // Recalculates from fresh statistics and saved odds; spends no odds quota.
                    if !model.statsKey.isEmpty && !model.oddsKey.isEmpty {
                        await model.refresh(includingOdds: false)
                    }
                }
        }
    }
}
