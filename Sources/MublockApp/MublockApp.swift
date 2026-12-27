import SwiftUI

@main
struct MublockApp: App {
    @State private var model = AppModel()

    init() {
        if ProcessInfo.processInfo.environment["MUBLOCK_SELFTEST"] == "1" {
            print(CLIExecutor.helperURL()?.path ?? "nil")
            exit(0)
        }
        SnapshotRenderer.runIfRequested()
    }

    var body: some Scene {
        WindowGroup("mublock") {
            ContentView(model: model)
                .environment(\.appTheme, AppTheme.system)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(
            width: AppTheme.system.layout.windowDefaultWidth,
            height: AppTheme.system.layout.windowDefaultHeight
        )
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
