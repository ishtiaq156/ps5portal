import SwiftUI

@MainActor
final class PortalAppDelegate: NSObject, NSApplicationDelegate {
    let updater = PortalUpdater()

    func applicationWillTerminate(_ notification: Notification) {
        updater.stop()
        PortalModel.shared.stop()
    }
}

@main
struct PS5PortalApp: App {
    @NSApplicationDelegateAdaptor(PortalAppDelegate.self) private var appDelegate
    @State private var selection: SidebarItem? = .console
    @Environment(\.openWindow) private var openWindow
    @State private var model = PortalModel.shared

    var body: some Scene {
        Window("PS5 Portal", id: "portal") {
            ContentView(model: model, updater: appDelegate.updater, selection: $selection)
                .frame(minWidth: 480, minHeight: 360)
                .task { await model.start() }
                .task { await appDelegate.updater.monitor() }
        }
        .defaultSize(width: 760, height: 600)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About PS5 Portal") {
                    openWindow(id: "portal")
                    selection = .about
                }
                Button("Check for Updates…") {
                    openWindow(id: "portal")
                    selection = .settings
                    Task { await appDelegate.updater.check() }
                }
            }
            CommandGroup(replacing: .newItem) { }
        }
    }
}

